# frozen_string_literal: true

module AccountRecovery
  class ResendRequestNotice
    SIGNED_ID_PURPOSE = :account_recovery_resend_request_notice
    SIGNED_ID_EXPIRATION = 30.minutes.freeze

    INVALID_REQUEST = :invalid_request
    NOT_WAITING = :not_waiting
    RATE_LIMITED = :rate_limited
    NO_EMAIL_ADDRESS = :no_email_address

    Result = Struct.new(:success, :failure_reason, :account_recovery_request, keyword_init: true) do
      def success?
        !!success
      end
    end

    def self.signed_id_for(account_recovery_request)
      account_recovery_request.signed_id(
        purpose: SIGNED_ID_PURPOSE,
        expires_in: SIGNED_ID_EXPIRATION,
      )
    end

    def initialize(signed_id:)
      @signed_id = signed_id
    end

    def call
      recovery_request = AccountRecoveryRequest.find_signed(
        signed_id,
        purpose: SIGNED_ID_PURPOSE,
      )
      return failure(INVALID_REQUEST) if recovery_request.blank?

      recovery_request.with_lock do
        return failure(NOT_WAITING, recovery_request) if recovery_request.state != AccountRecoveryRequest::WAITING

        rate_limiter = RateLimiter.new(
          user: recovery_request.user,
          rate_limit_type: :account_recovery_request,
        )
        return failure(RATE_LIMITED, recovery_request) if rate_limiter.limited?

        email_address = recovery_request.user.last_sign_in_email_address
        return failure(NO_EMAIL_ADDRESS, recovery_request) if email_address.blank?

        rate_limiter.increment!
        UserMailer.with(user: recovery_request.user, email_address: email_address)
          .account_recovery_request.deliver_now_or_later

        Result.new(success: true, account_recovery_request: recovery_request)
      end
    end

    private

    attr_reader :signed_id

    def failure(reason, recovery_request = nil)
      Result.new(
        success: false,
        failure_reason: reason,
        account_recovery_request: recovery_request,
      )
    end
  end
end
