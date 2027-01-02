# frozen_string_literal: true

# Lets a passkey open the user's encrypted profile attributes and site key in place of their
# password, with the WebAuthn PRF extension. See UnlockKeys::Vault.
module PasskeyUnlockConcern
  extend ActiveSupport::Concern

  # Called after a valid assertion. Only an assertion in which the authenticator verified the user
  # counts: a passkey used for possession alone must not stand in for the password, and CTAP2
  # authenticators return a different PRF result with and without user verification.
  def unlock_with_passkey(webauthn_configuration:, user_verified:)
    return if !UnlockKeys::Vault.enabled? || !user_verified

    passkey_unlock_vault.unlock_with_passkey(webauthn_configuration, prf_output_param)
  end

  # Called after the correct password is entered, once the profile and site key are opened with it.
  def unlock_with_password(password)
    return if !UnlockKeys::Vault.enabled?

    passkey_unlock_vault.unlock_with_password(password)
  end

  def prf_output_param
    value = params[:prf_output]
    value if value.is_a?(String) && value.present?
  end

  def passkey_unlock_vault
    @passkey_unlock_vault ||= UnlockKeys::Vault.new(user: current_user, user_session:, analytics:)
  end
end
