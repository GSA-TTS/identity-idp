# frozen_string_literal: true

# A person's unlock key wrapped under the WebAuthn PRF output of one of their passkeys.
class WebauthnUnlockWrap < ApplicationRecord
  belongs_to :unlock_key
  belongs_to :webauthn_configuration

  validates :encrypted_key, presence: true
end
