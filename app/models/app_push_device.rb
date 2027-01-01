# frozen_string_literal: true

# A phone whose owner turned on alerts in the app. It belongs to the account, not to the session
# that registered it: a session ends after 15 minutes and alerts have to keep arriving.
class AppPushDevice < ApplicationRecord
  PLATFORMS = %w[ios android].freeze
  KINDS = %w[sign_in account_change sign_in_approval].freeze
  MAX_PER_USER = 10

  belongs_to :user, inverse_of: :app_push_devices
  belongs_to :device

  scope :wanting, ->(kind) { where('? = ANY(app_push_devices.kinds)', kind) }

  # @param cookie_uuid [String, nil] the device cookie, which the app keeps as a browser does
  scope :holding_cookie, ->(cookie_uuid) { joins(:device).where(device: { cookie_uuid: }) }
end
