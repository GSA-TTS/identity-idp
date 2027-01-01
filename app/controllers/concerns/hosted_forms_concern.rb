# frozen_string_literal: true

# What every Forms endpoint has in common: the flag, JSON, and how an error is said.
module HostedFormsConcern
  extend ActiveSupport::Concern
  include RenderConditionConcern

  included do
    check_or_render_not_found -> { IdentityConfig.store.hosted_forms_enabled }
    respond_to :json
  end

  private

  def render_error(error, status, **details)
    render json: { error:, **details }, status:
  end

  # @param [Hash, nil] envelopes as the client sent them, which SealedEnvelope checks
  def envelopes_param
    params.permit(envelopes: {})[:envelopes].to_h
  end

  # Analytics say which form and which submission, and never who or what.
  def submission_analytics(submission)
    {
      issuer: submission.issuer,
      form_id: submission.hosted_form.uuid,
      form_version: submission.hosted_form_version.number,
      submission_id: submission.uuid,
    }
  end

  # A count in a fixed window, so a busy form recovers on its own. RateLimiter's window starts
  # again with every attempt, which suits one person and not a crowd.
  def over_limit?(key, max_requests:)
    RedisRateLimiter.new(
      key: "hosted-forms:#{key}", max_requests:, interval: 1.minute,
    ).attempt! { false }
  rescue RedisRateLimiter::LimitError
    response.set_header('Retry-After', '60')
    true
  end
end
