# frozen_string_literal: true

# Handles a document capture on RiskOS once it finishes. Runs when RiskOS sends a webhook, and from
# the wait page if none arrives. It is safe to run more than once for the same evaluation.
class SocureRiskosEvaluationJob < ApplicationJob
  include JobHelpers::RiskosRetryHelper

  queue_as :high_socure_docv

  attr_reader :document_capture_session, :eval_id

  # @param [String] document_capture_session_uuid
  # @param [String] eval_id
  # @param [Boolean] async false when a user is waiting for this to finish. Nothing is retried then.
  def perform(document_capture_session_uuid:, eval_id:, async: true)
    @document_capture_session = DocumentCaptureSession.find_by(uuid: document_capture_session_uuid)
    @eval_id = eval_id

    # The user may have started another capture since, which also forgets the last result. So if
    # there is a result, this evaluation was already handled.
    return if document_capture_session&.socure_riskos_eval_id != eval_id
    return if document_capture_session.load_result.present?

    max_retries = async ? Proofing::Socure::Riskos::Client::MAX_RETRIES : 0
    evaluation = Proofing::Socure::Riskos::Client
      .new(service_name: 'socure_riskos_evaluation')
      .fetch_evaluation(eval_id:, max_retries:)
    return if evaluation.paused?

    # An expired link or declined consent is not an attempt, and has no result to get. RiskOS may
    # also still be running. Then the webhook gets the result later.
    if evaluation.completed? && evaluation.capture_completed?
      count_attempt
      SocureDocvResultsJob.perform_now(
        document_capture_session_uuid:,
        async:,
        riskos_eval_id: eval_id,
        riskos_evaluation: evaluation,
      )
    end

    clear_used_link
  rescue Proofing::TimeoutError, Proofing::Socure::Riskos::Error => err
    NewRelic::Agent.notice_error(err)
    # When the wait page gives up, a retry needs a new link.
    async ? retry_riskos_later(err) : clear_used_link
  end

  private

  # The link no longer works, so a retry needs a new one. This has to come last. Otherwise the user
  # could start another capture before the result of this one is stored.
  def clear_used_link
    document_capture_session.with_lock do
      # Choosing another type of ID starts another capture without waiting for this one.
      next if document_capture_session.socure_riskos_eval_id != eval_id
      document_capture_session.update!(socure_docv_capture_app_url: nil)
    end
  end

  def count_attempt
    return unless ReplayGuard.first_use?(
      namespace: 'socure:riskos_attempt',
      scope: document_capture_session.uuid,
      value: eval_id,
      ttl: 1.day.in_seconds,
    )

    RateLimiter.new(
      user: document_capture_session.user,
      rate_limit_type: :idv_doc_auth,
    ).increment!
  end
end
