# frozen_string_literal: true

module AccountRecoverySuspendable
  extend ActiveSupport::Concern

  # Keyed by #friendly_name. A new MFA type must be added here as well as to
  # AccountRecovery::SuspendExistingMfa.configuration_associations and
  # UserMailer::RECOVERY_MFA_METHOD_NAMES.
  REMOVAL_EVENT_TYPES = {
    auth_app: :authenticator_disabled,
    backup_codes: :backup_codes_removed,
    phone: :phone_removed,
    piv_cac: :piv_cac_disabled,
    webauthn: :webauthn_key_removed,
    webauthn_platform: :webauthn_platform_removed,
  }.freeze

  included do
    scope :available_for_authentication, -> { where(account_recovery_request_id: nil) }
  end

  def suspended_for_account_recovery?
    account_recovery_request_id.present?
  end
end
