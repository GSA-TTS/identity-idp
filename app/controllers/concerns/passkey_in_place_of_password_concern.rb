# frozen_string_literal: true

# An account made from an ID in the native app has a passkey and no password. Where a page asks for
# the password to encrypt or to open what was verified about someone, this asks for the passkey.
module PasskeyInPlaceOfPasswordConcern
  extend ActiveSupport::Concern
  include PasskeyUnlockConcern

  private

  def passkey_in_place_of_password?
    UnlockKeys::Vault.enabled? && !current_user.password_set? && unlock_passkeys.any?
  end

  # Once some passkeys open what was verified, the others are no use here.
  def unlock_passkeys
    @unlock_passkeys ||= begin
      passkeys = current_user.webauthn_configurations.platform_authenticators
      passkeys.joins(:unlock_wrap).presence || passkeys
    end
  end

  def prepare_passkey_prompt
    user_session[:webauthn_challenge] = WebAuthn::Credential.options_for_get.challenge.bytes
    @passkey_credentials = unlock_passkeys.map do |passkey|
      { id: passkey.credential_id, transports: passkey.transports }
    end
  end

  # @param [Boolean] create Whether the passkey may open what is about to be saved, rather than
  #   something saved before
  # @return [Boolean] Whether the person used a passkey that does what their password would
  def opened_with_passkey?(create: false)
    form = WebauthnVerificationForm.new(
      user: current_user,
      platform_authenticator: true,
      url_options:,
      protocol: request.protocol,
      challenge: user_session.delete(:webauthn_challenge),
      **passkey_params.to_h.symbolize_keys,
    )
    return false if !form.submit.success? || !form.user_verified?

    outcome = passkey_unlock_vault.unlock_with_passkey(
      form.webauthn_configuration,
      prf_output_param,
      create:,
    )
    %i[unlocked wrapped].include?(outcome)
  end

  # Permitting the parameters also discards any that aren't plain strings.
  def passkey_params
    params.permit(
      :authenticator_data,
      :client_data_json,
      :signature,
      :credential_id,
      :webauthn_error,
      :screen_lock_error,
    )
  end
end
