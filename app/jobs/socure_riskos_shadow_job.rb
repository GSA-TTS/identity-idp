# frozen_string_literal: true

# Runs a check again on RiskOS and logs both results, to compare them. RiskOS's answer never affects
# the user. See Proofing::Socure::Riskos::ShadowMode for which checks are compared.
class SocureRiskosShadowJob < ApplicationJob
  include JobHelpers::StaleJobHelper
  include GoodJob::ActiveJobExtensions::Concurrency

  # Our queue time alarm ignores this queue, since these jobs can wait.
  queue_as :intentionally_delayed
  # Other jobs have priority 0. Lower numbers go first, so real checks never wait behind these.
  queue_with_priority 10

  # No more than this many run at once, so that a slow RiskOS cannot take up the workers that real
  # checks need. New ones are skipped while this many are waiting or running, although a burst can
  # queue a few more.
  good_job_control_concurrency_with(
    total_limit: -> { IdentityConfig.store.socure_riskos_shadow_max_jobs },
    key: name,
  )

  discard_on JobHelpers::StaleJobHelper::StaleJobError
  # The default is to keep trying, which would also keep the person's details waiting in the queue.
  discard_on GoodJob::ActiveJobExtensions::Concurrency::ConcurrencyExceededError

  # @param [String] product "kyc" or "phone_risk"
  # @param [String] step "verify_info" or "phone"
  # @param [String] encrypted_arguments the person's details, and the result of the real check
  # @param [String, nil] service_provider_issuer
  # @param [String] user_uuid
  def perform(product:, step:, encrypted_arguments:, service_provider_issuer:, user_uuid:)
    raise_stale_job! if stale_job?(enqueued_at)

    user = User.find_by(uuid: user_uuid)
    return if user.nil?

    arguments = decrypt(encrypted_arguments)
    real_result = summarize(arguments[:real_result], passed: arguments[:passed])
    timer = JobHelpers::Timer.new
    riskos_result = timer.time('vendor_request') do
      check_on_riskos(product:, user:, applicant_pii: arguments[:applicant_pii])
    end

    Analytics.new(user:, request: nil, session: {}, sp: service_provider_issuer)
      .idv_socure_riskos_shadow_result(
        product:,
        step:,
        agreement: agreement(real_result, riskos_result),
        real_result:,
        riskos_result:,
        vendor_request_time_in_ms: timer.results['vendor_request'],
      )
  end

  private

  def decrypt(encrypted_arguments)
    JSON.parse(
      Encryption::Encryptors::BackgroundProofingArgEncryptor.new.decrypt(encrypted_arguments),
      symbolize_names: true,
    )
  end

  def check_on_riskos(product:, user:, applicant_pii:)
    result = proofer(product:, user:).proof(applicant_pii)
    summarize(result.to_h, passed: passed?(product:, result:, applicant_pii:))
  rescue StandardError => err
    # Such as a response without the section we need. A failed job would set off an alarm.
    NewRelic::Agent.notice_error(err)
    { passed: false, success: false, timed_out: false, exception: err }
  end

  # Without analytics, so that these results are not counted as real ones.
  def proofer(product:, user:)
    proofers = Proofing::Socure::Riskos::Proofers
    proofer_class = { 'kyc' => proofers::KycProofer, 'phone_risk' => proofers::PhoneRiskProofer }
      .fetch(product)

    proofer_class.new(
      Proofing::Socure::Riskos::Config.new(
        user_uuid: user.uuid,
        user_email: user.last_sign_in_email_address.email,
      ),
    )
  end

  # @return [Boolean] whether the user would have passed with this result. A state ID check can
  #   cover some of what an identity check could not match.
  def passed?(product:, result:, applicant_pii:)
    return result.success? unless product == 'kyc'

    Proofing::Resolution::ResolutionDecision.new(
      resolution_result: result,
      residential_resolution_result: nil,
      ipp_enrollment_in_progress: false,
      ipp_current_address_matches_id: nil,
      applicant_pii:,
      proofing_vendor: :socure_kyc,
    ).success?
  end

  # Only what helps to compare results. Everything here is safe to log.
  def summarize(result, passed:)
    summary = result.slice(
      :vendor_name,
      :success,
      :timed_out,
      :exception,
      :transaction_id,
      :reason_codes,
      :verified_attributes,
      :attributes_requiring_additional_verification,
      :socure_api,
      :socure_riskos,
    )
    # Other vendors use this for details that are not comparable.
    if result[:socure_api]
      phone_scores = result[:result].to_h.slice(:phonerisk, :name_phone_correlation)
        .transform_values { |check| check.slice(:score, :reason_codes) }
    end

    { passed:, **summary.compact, **phone_scores.to_h }
  end

  # @return [String] an error or a timeout on either side says nothing about the person, so it does
  #   not count as a disagreement
  def agreement(real_result, riskos_result)
    return 'not_compared' if real_result[:exception] || riskos_result[:exception]

    case [real_result[:passed], riskos_result[:passed]]
    when [true, true] then 'both_passed'
    when [false, false] then 'both_failed'
    when [true, false] then 'only_real_check_passed'
    else 'only_riskos_passed'
    end
  end
end
