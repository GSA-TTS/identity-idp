# frozen_string_literal: true

# Sends one alert to one phone.
class AppPushJob < ApplicationJob
  queue_as :default

  self.enqueue_after_transaction_commit = true

  class DeliveryError < StandardError; end

  retry_on(DeliveryError, wait: :polynomially_longer, attempts: 5) do
    # Each try is logged, so there is nothing to add when the last one fails.
  end

  def self.warning_error_classes
    [DeliveryError]
  end

  def perform(push_device_id:, user_id:, kind:, id:, badge:, body:, expires_at:)
    return if !IdentityConfig.store.native_app_push_enabled

    # By now the phone may have signed out, or belong to another account.
    push_device = AppPushDevice.find_by(id: push_device_id, user_id:)
    return if !push_device

    response =
      if expires_at.past?
        AppPush::Response.new(status: :expired, extra: {})
      else
        message = AppPush::Message.new(kind:, id:, badge:, body:, expires_at:)
        AppPush.adapter.deliver(push_device:, message:)
      end

    sent = response.status == :sent
    Analytics.new(user: push_device.user, request: nil, session: {}, sp: nil).app_push_sent(
      success: sent,
      kind:,
      platform: push_device.platform,
      error: sent ? nil : response.status,
      attempt: executions,
      **response.extra,
    )

    push_device.destroy if response.status == :dead_token
    raise DeliveryError, response.status.to_s if response.status == :temporary_failure
  end
end
