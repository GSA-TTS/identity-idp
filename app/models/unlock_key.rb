# frozen_string_literal: true

# A person's unlock key: 32 random bytes that encrypt a second copy of their verified profile
# attributes and site key. The key itself is stored only wrapped, under the password and under each
# passkey that supports the WebAuthn PRF extension, so a passkey can open what a password opens.
class UnlockKey < ApplicationRecord
  belongs_to :user
  has_many :webauthn_unlock_wraps, dependent: :destroy

  validates :key_check, presence: true

  # Removes the key, every passkey wrap of it, and every copy it encrypted, for when the password
  # is reset and nothing the person holds should open the old data any more.
  def self.forget_for!(user)
    # rubocop:disable Rails/SkipsModelValidations
    transaction do
      where(user_id: user.id).destroy_all
      Profile.where(user_id: user.id).where.not(encrypted_pii_unlock_key_multi_region: nil)
        .update_all(encrypted_pii_unlock_key_multi_region: nil)
      SiteKey.where(user_id: user.id).update_all(encrypted_private_key_unlock_key: nil)
    end
    # rubocop:enable Rails/SkipsModelValidations
    user.association(:unlock_key).reset
  end
end
