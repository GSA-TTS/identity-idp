# frozen_string_literal: true

module NDS
  # NDS passkey / security key verify button; renders only in the NDS bucket.
  # Emits the same lg-webauthn-verify-button contract as the default
  # WebauthnVerifyButtonComponent (spinner, webauthn-verify-button__button
  # submit, and the hidden credential/assertion inputs) so the existing custom
  # element drives it unchanged, with design-system markup: the DS spinner
  # "With visible text" status and a DS primary NDSButtonComponent submit
  # inside the <lg-submit-button> JS hook (no legacy SubmitButtonComponent
  # markup or loading-badge.gif), leaving layout to the NDS action stack.
  # The default WebauthnVerifyButtonComponent is unaffected.
  class WebauthnVerifyButtonComponent < BaseComponent
    attr_reader :credentials, :user_challenge, :tag_options

    # Reuse the default component's pack rather than adding a same-named NDS
    # sidecar: webpack keys entries by basename, so a second
    # webauthn_verify_button_component.ts would collide (see webpack.config.js).
    def self.scripts
      super + ::WebauthnVerifyButtonComponent.scripts + ::SubmitButtonComponent.scripts
    end

    def initialize(credentials:, user_challenge:, **tag_options)
      @credentials = credentials
      @user_challenge = user_challenge
      @tag_options = tag_options
    end
  end
end
