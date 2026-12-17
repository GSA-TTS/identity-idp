# frozen_string_literal: true

# Holds the new name a name-of-record-changed security event carries, KMS-encrypted, until the
# user confirms it at their next sign-in. Cleared once applied or expired.
class AddEncryptedPayloadToSecurityEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :security_events, :encrypted_payload, :text, comment: 'sensitive=true'
  end
end
