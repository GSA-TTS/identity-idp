# frozen_string_literal: true

# Renders the controls for signing in with a passkey (face or touch unlock) from the sign-in page.
# The button stays hidden unless the browser supports WebAuthn, so that users without JavaScript or
# on unsupported browsers see the sign-in page unchanged.
class PasskeySignInComponent < BaseComponent
  attr_reader :user_challenge, :hint, :button_options, :tag_options

  # @param hint [String, nil] Text shown below the button and used as its accessible description,
  #   such as the name Login.gov uses elsewhere for the same credential ("face or touch unlock").
  def initialize(user_challenge:, hint: nil, button_options: {}, **tag_options)
    @user_challenge = user_challenge
    @hint = hint
    @button_options = button_options
    @tag_options = tag_options
  end

  def hint_id
    "passkey-sign-in-hint-#{unique_id}"
  end
end
