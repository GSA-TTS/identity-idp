# frozen_string_literal: true

module AccountRecovery
  # Expires a request whose emailed recovery link lapsed without being used.
  class ReconcileRequest
    # @param account_recovery_request [AccountRecoveryRequest, nil]
    def initialize(account_recovery_request:)
      @account_recovery_request = account_recovery_request
    end

    # @return [Boolean] whether the request was expired
    def call(now: Time.current)
      return false if account_recovery_request.blank?
      return false unless [
        AccountRecoveryRequest::GRANTED,
        AccountRecoveryRequest::LINK_VERIFIED,
      ].include?(account_recovery_request.state)

      expires_at = account_recovery_request.token_expires_at
      return false if expires_at.present? && expires_at > now

      # expire! re-reads the request under a row lock and refuses one whose
      # password was verified in the meantime.
      account_recovery_request.expire!(
        reason: AccountRecoveryRequest::FAILURE_REASON_TOKEN_NOT_REDEEMED,
      )
    end

    private

    attr_reader :account_recovery_request
  end
end
