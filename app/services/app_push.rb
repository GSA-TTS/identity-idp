# frozen_string_literal: true

# Alerts on a person's phone, through the native app. PushNotification is something else: it tells
# partners what happened to an account.
module AppPush
  extend LocaleHelper

  # What became of one alert: :sent, :dead_token, :temporary_failure or :permanent_failure.
  # extra is for analytics.
  Response = Data.define(:status, :extra)

  # Queues an alert to each phone that wants this kind. Inside a transaction, nothing is queued
  # unless it commits.
  #
  # A phone gets a line that says only that something happened. For a phone set to show details, the
  # block says what. It runs in the person's language, and only if a phone needs it.
  #
  #   AppPush.notify(user:, kind: 'sign_in', id:) { 'Signed in with second factor' }
  #
  # @param kind [String] one of AppPushDevice::KINDS
  # @param id [String] what a tap opens in the app: 8 to 64 URL-safe characters that reveal nothing
  # @param badge [Integer, nil] the number on the app's icon, or nil to leave it as it is
  # @param expires_in [ActiveSupport::Duration] how long the alert is worth delivering
  # @param except_device [Device, nil] the known device the person is using, which needs no alert
  # @yieldreturn [String]
  def self.notify(user:, kind:, id:, badge: nil, expires_in: 1.hour, except_device: nil)
    return if !IdentityConfig.store.native_app_push_enabled

    push_devices = user.app_push_devices.wanting(kind).to_a
    push_devices.reject! { |phone| phone.device_id == except_device.id } if except_device
    return if push_devices.empty? || rate_limited?(user:, kind:)

    with_user_locale(user) do
      details = yield if block_given? && push_devices.any?(&:previews)

      push_devices.each do |push_device|
        AppPushJob.perform_later(
          push_device_id: push_device.id,
          user_id: user.id,
          kind:,
          id:,
          badge:,
          body: (details if push_device.previews) || Message.fixed_line(kind),
          expires_at: expires_in.from_now,
        )
      end
    end
  end

  def self.adapter
    case IdentityConfig.store.native_app_push_adapter
    when :pinpoint then PinpointAdapter.new
    when :test then TestAdapter.new
    end
  end

  # Each kind has its own count, so a burst of one can't use up another's.
  private_class_method def self.rate_limited?(user:, kind:)
    RedisRateLimiter.new(
      key: "app-push-#{user.id}-#{kind}",
      max_requests: IdentityConfig.store.native_app_push_rate_limit_max_requests,
      interval: IdentityConfig.store.native_app_push_rate_limit_interval,
    ).attempt! { false }
  rescue RedisRateLimiter::LimitError
    Analytics.new(user:, request: nil, session: {}, sp: nil)
      .app_push_sent(success: false, kind:, error: :rate_limited)
    true
  end
end
