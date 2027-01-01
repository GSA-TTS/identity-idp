# frozen_string_literal: true

module AccountRecovery
  # Expires a request whose replacement MFA window lapsed after password
  # verification, restores the suspended MFA, and notifies the user.
  class ExpireReplacementMfaWindow
    # @param account_recovery_request [AccountRecoveryRequest]
    def initialize(account_recovery_request:)
      @account_recovery_request = account_recovery_request
    end

    # @return [Boolean] whether the request was expired
    def call(now: Time.zone.now)
      return false unless account_recovery_request.replacement_mfa_window_lapsed?(now:)

      expired = account_recovery_request.with_lock do
        next false unless account_recovery_request.replacement_mfa_window_lapsed?(now:)

        restore_suspended_mfa
        account_recovery_request.expire_replacement_mfa_window!(now:)
      end

      notify_user if expired
      expired
    end

    private

    attr_reader :account_recovery_request

    # Suspended MFA is excluded from authentication regardless of request state,
    # so it must be restored with the expiry or the user is left with none.
    def restore_suspended_mfa
      SuspendExistingMfa.configuration_associations(user).each do |association|
        # rubocop:disable Rails/SkipsModelValidations
        association.where(account_recovery_request_id: account_recovery_request.id)
          .update_all(account_recovery_request_id: nil)
        # rubocop:enable Rails/SkipsModelValidations
      end
    end

    def notify_user
      user.confirmed_email_addresses.each do |email_address|
        UserMailer.with(user:, email_address:).account_recovery_expired.deliver_now_or_later
      end
    end

    def user
      account_recovery_request.user
    end
  end
end
