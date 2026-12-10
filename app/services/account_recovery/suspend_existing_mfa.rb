# frozen_string_literal: true

module AccountRecovery
  class SuspendExistingMfa
    # Include suspended configurations so completion can find them too.
    def self.configuration_associations(user)
      [
        user.phone_configurations,
        user.auth_app_configurations,
        user.webauthn_configurations,
        user.piv_cac_configurations,
        user.backup_code_configurations,
      ]
    end

    def initialize(account_recovery_request:)
      @account_recovery_request = account_recovery_request
    end

    # Caller must hold the recovery request lock.
    # @return [Boolean] whether the request advanced to replacement_mfa_pending
    def call
      suspend_configurations
      clear_otp_and_revoke_remembered_devices
      account_recovery_request.transition_to!(AccountRecoveryRequest::REPLACEMENT_MFA_PENDING)
    end

    private

    attr_reader :account_recovery_request

    def suspend_configurations
      # Tagging excludes these configurations from authentication; completion deletes them.
      self.class.configuration_associations(user).each do |association|
        # rubocop:disable Rails/SkipsModelValidations
        association.update_all(
          account_recovery_request_id: account_recovery_request.id,
        )
        # rubocop:enable Rails/SkipsModelValidations
      end
    end

    def clear_otp_and_revoke_remembered_devices
      user.update!(
        direct_otp: nil,
        direct_otp_sent_at: nil,
        remember_device_revoked_at: Time.zone.now,
      )
    end

    def user
      account_recovery_request.user
    end
  end
end
