# frozen_string_literal: true

class RiscDeliveryJob < ApplicationJob
  queue_as :low

  # The partner's server could not be reached, or asked us to try again
  class DeliveryError < StandardError
    attr_reader :status, :retry_after

    def initialize(message, status: nil, retry_after: 0)
      super(message)
      @status = status
      @retry_after = retry_after
    end
  end

  # Nothing was sent, because this address has failed many times in a row
  class AddressPausedError < StandardError; end

  NETWORK_ERRORS = [
    Faraday::TimeoutError,
    Faraday::ConnectionFailed,
    Faraday::SSLError,
    Errno::ECONNREFUSED,
  ].freeze

  # Any other 4xx answer means that the partner refused the event, so it is not sent again.
  RETRYABLE_CLIENT_ERRORS = [408, 429].freeze

  # Each of these undoes the other, so an old one must not arrive after a newer one.
  OPPOSITE_EVENT_TYPES = [
    PushNotification::AccountDisabledEvent::EVENT_TYPE,
    PushNotification::AccountEnabledEvent::EVENT_TYPE,
  ].freeze

  # How many times this event has been sent, kept with the job between tries
  attr_writer :attempts_made

  rescue_from(DeliveryError) do |error|
    if attempts_made < IdentityConfig.store.risc_notifications_max_attempts
      # The same growing wait as `retry_on wait: :polynomially_longer`
      backoff = (attempts_made ** 4) * (1 + (rand * self.class.retry_jitter)) + 2
      retry_or_give_up(wait: [backoff, error.retry_after].max, error:)
    else
      track_final_failure(error)
    end
  end

  # A pause is not a try, so it does not count towards the limit.
  rescue_from(AddressPausedError) do |error|
    # Spread the waiting events over as long as a pause lasts. If they all woke when it ends, they
    # would hold up the other jobs in the queue.
    spread = rand(1..address_health.pause_seconds)
    retry_or_give_up(wait: address_health.paused_for + spread, error:)
  end

  retry_on RedisRateLimiter::LimitError,
           wait: :polynomially_longer,
           attempts: 10 do |job, exception|
             args = job.arguments.first
             job.track_event(
               success: false,
               error: exception.message,
               event_type: args[:event_type],
               issuer: args[:issuer],
               user: args[:user],
             )
           end

  def self.warning_error_classes
    [DeliveryError, AddressPausedError, RedisRateLimiter::LimitError]
  end

  def serialize
    super.merge('attempts_made' => attempts_made)
  end

  def deserialize(job_data)
    super
    self.attempts_made = job_data['attempts_made']
  end

  def attempts_made
    @attempts_made || 0
  end

  def perform(
    event_type:,
    issuer:,
    jwt:,
    push_notification_url:,
    now: Time.zone.now,
    user: nil
  )
    if token_expires_at(jwt).past?
      track_event(error: 'token_expired', event_type:, issuer:, success: false, user:)
      return
    end

    if superseded?(jwt:, event_type:, push_notification_url:)
      track_event(error: 'superseded', event_type:, issuer:, success: false, user:)
      return
    end

    health = address_health(push_notification_url)
    raise AddressPausedError, 'address_paused' if health.paused?

    response = rate_limiter(push_notification_url).attempt!(now) do
      self.attempts_made += 1
      faraday.post(
        push_notification_url,
        jwt,
        'Accept' => 'application/json',
        'Content-Type' => 'application/secevent+jwt',
      ) do |req|
        req.options.context = {
          service_name: 'risc_http_push_async',
        }
      end
    end

    if retryable?(response)
      health.record_failure
      raise DeliveryError.new(
        'http_push_error',
        status: response.status,
        retry_after: retry_after_seconds(response),
      )
    end

    health.record_answer
    track_event(
      error: response.success? ? nil : 'http_push_error',
      event_type:,
      issuer:,
      status: response.status,
      success: response.success?,
      user:,
    )
  rescue *NETWORK_ERRORS => e
    health.record_failure
    raise DeliveryError.new(e.message)
  end

  def rate_limiter(url)
    url_overrides = IdentityConfig.store.risc_notifications_rate_limit_overrides.fetch(url, {})

    RedisRateLimiter.new(
      key: "push-notification-#{url}",
      max_requests: url_overrides['max_requests'] ||
        IdentityConfig.store.risc_notifications_rate_limit_max_requests,
      interval: url_overrides['interval'] ||
        IdentityConfig.store.risc_notifications_rate_limit_interval,
    )
  end

  def faraday
    @faraday ||= Faraday.new do |f|
      f.request :instrumentation, name: 'request_log.faraday'
      f.adapter :net_http
      f.options.timeout = IdentityConfig.store.risc_notifications_request_timeout
    end
  end

  def address_health(url = arguments.first[:push_notification_url])
    PushNotification::AddressHealth.new(url)
  end

  def track_event(event_type:, issuer:, success:, user:, error: nil, status: nil)
    analytics(user).risc_security_event_pushed(
      attempts: attempts_made,
      client_id: issuer,
      error:,
      event_type:,
      status:,
      success:,
    )
  end

  def analytics(user)
    @analytics ||= Analytics.new(
      request: nil,
      session: {},
      sp: nil,
      user: user || AnonymousUser.new,
    )
  end

  private

  def retryable?(response)
    response.status >= 500 || RETRYABLE_CLIENT_ERRORS.include?(response.status)
  end

  # `Retry-After` is either a number of seconds or a date
  def retry_after_seconds(response)
    value = response.headers['Retry-After'].to_s.strip
    return value.to_i if value.match?(/\A\d+\z/)

    (Time.httpdate(value) - Time.zone.now).ceil.clamp(0..)
  rescue ArgumentError
    0
  end

  # Whether a newer event that says the opposite has been ready to send for the same person and
  # address. If not, this one becomes the newest.
  def superseded?(jwt:, event_type:, push_notification_url:)
    return false unless OPPOSITE_EVENT_TYPES.include?(event_type)

    payload = token_payload(jwt)
    sub = payload.dig('events', event_type, 'subject', 'sub')
    key = "push-notification-newest:#{Digest::SHA256.hexdigest("#{push_notification_url} #{sub}")}"
    issued_at = payload['iat'].to_i

    REDIS_THROTTLE_POOL.with do |redis|
      next true if issued_at < redis.get(key).to_i

      redis.set(key, issued_at, ex: 12.hours.to_i)
      false
    end
  end

  # A token that does not say when it expires is treated as expired
  def token_expires_at(jwt)
    Time.zone.at(token_payload(jwt)['exp'].to_i)
  end

  def token_payload(jwt)
    JWT.decode(jwt, nil, false).first
  end

  def retry_or_give_up(wait:, error:)
    if wait.seconds.from_now < token_expires_at(arguments.first[:jwt])
      retry_job(wait:, error:)
    else
      track_final_failure(error)
    end
  end

  def track_final_failure(error)
    instrument(:retry_stopped, error:)
    args = arguments.first
    track_event(
      success: false,
      error: error.message,
      status: error.try(:status),
      event_type: args[:event_type],
      issuer: args[:issuer],
      user: args[:user],
    )
  end
end
