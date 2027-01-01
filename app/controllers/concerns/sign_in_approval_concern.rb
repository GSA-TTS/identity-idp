# frozen_string_literal: true

module SignInApprovalConcern
  # Approving on the phone is for signing in, not for confirming a change to the account. It isn't
  # phishing-resistant, so it doesn't count where an agency asks for that or for a PIV or CAC.
  def sign_in_approval_allowed?
    UserSessionContext.authentication_context?(context) &&
      !service_provider_mfa_policy.phishing_resistant_required? &&
      !service_provider_mfa_policy.piv_cac_required? &&
      TwoFactorAuthentication::SignInApprovalPolicy.new(current_user).enabled?
  end
end
