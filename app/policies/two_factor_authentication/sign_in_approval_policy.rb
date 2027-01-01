# frozen_string_literal: true

module TwoFactorAuthentication
  # Whether a person can approve a sign-in on a computer from their phone. They have to have turned
  # it on, and the phone needs a passkey to approve with.
  class SignInApprovalPolicy
    def initialize(user)
      @user = user
    end

    def enabled?
      IdentityConfig.store.sign_in_approval_enabled &&
        user.sign_in_approval_enabled_at.present? &&
        MfaContext.new(user).webauthn_platform_configurations.any?
    end

    private

    attr_reader :user
  end
end
