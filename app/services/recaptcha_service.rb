# frozen_string_literal: true

class RecaptchaService
  attr_reader :recaptcha_client

  # Pass the policy per call so GAPIC uses our initial delay on the first retry.
  # Both RPCs use their configured timeout across all attempts.
  # https://github.com/googleapis/ruby-core-libraries/blob/gapic-common/v1.3.0/gapic-common/lib/gapic/common/retry_policy.rb#L165-L169
  RETRY_POLICY = {
    initial_delay: 0.2,
    max_delay: 1.0,
    multiplier: 2.0,
    jitter: 0.1,
    retry_codes: ['UNAVAILABLE'],
  }.freeze

  # Google failures that should not block the user. Errors that likely indicate a problem with our
  # request or configuration (e.g. InvalidArgumentError) are intentionally excluded so they surface.
  # See: https://docs.cloud.google.com/ruby/docs/reference/google-cloud-errors/latest
  FAIL_OPEN_ERRORS = [
    Google::Cloud::UnavailableError,
    Google::Cloud::DeadlineExceededError,
    Google::Cloud::InternalError,
    Google::Cloud::ResourceExhaustedError,
  ].freeze

  RecaptchaResult = Struct.new(
    :success,
    :assessment_id,
    :score,
    :errors,
    :reasons,
    :extended_verdict_reasons,
    keyword_init: true,
  ) do
    alias_method :success?, :success

    def initialize(success:, assessment_id: nil, score: nil,
                   errors: [], reasons: [], extended_verdict_reasons: [])
      super
    end
  end

  def initialize
    credentials = Google::Auth::APIKeyCredentials.make_creds(
      api_key: IdentityConfig.store.recaptcha_enterprise_api_key,
    )

    timeout = IdentityConfig.store.recaptcha_request_timeout_in_seconds

    @recaptcha_client = Google::Cloud::RecaptchaEnterprise.recaptcha_enterprise_service do |config|
      config.credentials = credentials
      config.rpcs.create_assessment.timeout = timeout
      config.rpcs.annotate_assessment.timeout = timeout
    end
  end

  def create_assessment(
    recaptcha_token:,
    recaptcha_action:,
    user_agent: nil,
    user_ip_address: nil,
    ja3_fingerprint: nil,
    ja4_fingerprint: nil
  )
    event = {
      site_key: IdentityConfig.store.recaptcha_site_key,
      token: recaptcha_token,
    }
    if FeatureManagement.recaptcha_enterprise_additional_context_enabled?
      event[:user_agent] = user_agent if user_agent.present?
      event[:user_ip_address] = user_ip_address if user_ip_address.present?
      event[:ja3] = ja3_fingerprint if ja3_fingerprint.present?
      event[:ja4] = ja4_fingerprint if ja4_fingerprint.present?
    end

    request = {
      parent: "projects/#{IdentityConfig.store.recaptcha_enterprise_project_id}",
      assessment: {
        event:,
      },
    }

    response = recaptcha_client.create_assessment(request, { retry_policy: RETRY_POLICY })
    if response.token_properties.valid
      if response.token_properties.action == recaptcha_action
        RecaptchaResult.new(
          success: true,
          assessment_id: response.name,
          score: response.risk_analysis.score,
          reasons: response.risk_analysis.reasons,
          extended_verdict_reasons: response.risk_analysis.extended_verdict_reasons,
        )
      else
        RecaptchaResult.new(
          success: false,
          errors: [
            "Unexpected action #{response.token_properties.action}, expected #{recaptcha_action}",
          ],
        )
      end
    else
      RecaptchaResult.new(success: false, errors: [response.token_properties.invalid_reason])
    end
  end

  def annotate_assessment(assessment_id:, reason:, annotation:)
    request = Google::Cloud::RecaptchaEnterprise::V1::AnnotateAssessmentRequest.new(
      name: assessment_id,
      reasons: Array(reason),
      annotation:,
    )

    recaptcha_client.annotate_assessment(request, { retry_policy: RETRY_POLICY })
  end
end
