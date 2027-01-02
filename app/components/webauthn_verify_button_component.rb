# frozen_string_literal: true

class WebauthnVerifyButtonComponent < BaseComponent
  attr_reader :credentials, :user_challenge, :prf_salt, :tag_options

  # @param prf_salt [String, nil] Base64-encoded salt at which to evaluate the passkey's PRF, so
  #   that it can unlock the user's encrypted data. See UnlockKeys::Vault.
  def initialize(credentials:, user_challenge:, prf_salt: nil, **tag_options)
    @credentials = credentials
    @user_challenge = user_challenge
    @prf_salt = prf_salt
    @tag_options = tag_options
  end
end
