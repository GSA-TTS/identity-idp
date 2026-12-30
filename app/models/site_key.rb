# frozen_string_literal: true

# A person's site key: a 32-byte AES-256 key, wrapped under their password.
class SiteKey < ApplicationRecord
  belongs_to :user

  validates :encrypted_private_key, presence: true

  # A password reset cannot rewrap the key, and nothing else can open it, so the row goes and
  # the next sign-in to a listed client makes a new key.
  def forget_password!
    destroy!
    user.association(:site_key).reset
  end
end
