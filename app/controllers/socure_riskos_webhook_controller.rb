# frozen_string_literal: true

# Receives webhooks from RiskOS. They are not signed, so the body is only used to find out which
# evaluation finished. SocureRiskosEvaluationJob gets the outcome from RiskOS itself.
class SocureRiskosWebhookController < ApplicationController
  include RenderConditionConcern

  EVALUATION_COMPLETED = 'evaluation_completed'
  # The notes Socure adds during a capture. Other notes are free text, so they are not logged.
  CAPTURE_PROGRESS_NOTES = [
    'Capture App Opened',
    'Document Front Uploaded',
    'Document Back Uploaded',
    'Document Selfie Uploaded',
    'Documents Upload Successful',
    'Session Complete',
    'Session Expired',
    'Consent Declined',
  ].freeze

  skip_before_action :verify_authenticity_token
  # Not tied to socure_riskos_enabled, so that captures in progress can finish after it is turned
  # off.
  check_or_render_not_found -> { IdentityConfig.store.socure_docv_enabled }
  before_action :check_token

  def create
    log_webhook_receipt
    handle_completed_evaluation if webhook_params[:event_type] == EVALUATION_COMPLETED
    render json: { message: 'Webhook received.' }
  rescue StandardError => e
    NewRelic::Agent.notice_error(e)
    # RiskOS resends a webhook after a 503, but not after a 500. It is safe to handle one twice.
    render json: { message: 'Try again later.' }, status: :service_unavailable
  end

  private

  def check_token
    return if token_valid?
    render json: { message: 'Invalid token.' }, status: :unauthorized
  end

  def token_valid?
    token = request.headers['Authorization'].to_s[/\ABearer (\S+)\z/i, 1]
    return false if token.blank?

    valid_tokens.any? { |valid| ActiveSupport::SecurityUtils.secure_compare(token, valid) }
  end

  def valid_tokens
    [
      IdentityConfig.store.socure_riskos_webhook_bearer_token,
      *IdentityConfig.store.socure_riskos_webhook_bearer_token_queue,
    ].compact_blank
  end

  def handle_completed_evaluation
    return if document_capture_session.nil?

    job_arguments = { document_capture_session_uuid: document_capture_session.uuid, eval_id: }
    if IdentityConfig.store.ruby_workers_idv_enabled
      SocureRiskosEvaluationJob.perform_later(**job_arguments)
    else
      SocureRiskosEvaluationJob.perform_now(**job_arguments)
    end
  end

  def document_capture_session
    return @document_capture_session if defined?(@document_capture_session)
    @document_capture_session = eval_id.presence &&
                                DocumentCaptureSession.find_by(socure_riskos_eval_id: eval_id)
  end

  def eval_id
    webhook_params.dig(:data, :eval_id)
  end

  def capture_progress
    note = webhook_params.dig(:data, :notes)
    note if CAPTURE_PROGRESS_NOTES.include?(note)
  end

  def log_webhook_receipt
    analytics.idv_doc_auth_socure_webhook_received(
      created_at: webhook_params[:event_at],
      customer_user_id: document_capture_session&.user&.uuid,
      docv_transaction_token: document_capture_session&.socure_docv_transaction_token,
      event_type: webhook_params[:event_type],
      issuer: document_capture_session&.issuer,
      reference_id: nil,
      user_id: document_capture_session&.user&.uuid,
      socure_api: Proofing::Socure::ApiSelector::RISKOS,
      eval_id:,
      capture_progress:,
    )
  end

  # The body also has the person's document data. Permitting only these keys keeps it out of
  # everything this controller does.
  def webhook_params
    @webhook_params ||= params.permit(
      :event_id,
      :event_at,
      :event_type,
      data: [:eval_id, :notes],
    )
  end
end
