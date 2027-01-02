# frozen_string_literal: true

class CreateUnlockKeys < ActiveRecord::Migration[8.1]
  def change
    # A random per-user key that encrypts a passkey-openable copy of the user's verified profile
    # attributes and site key. It is wrapped under the password here, and under each passkey that
    # supports the WebAuthn PRF extension in webauthn_unlock_wraps.
    create_table :unlock_keys do |t|
      t.references :user, null: false, comment: 'sensitive=false',
                          foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.text :encrypted_key_password, comment: 'sensitive=true'
      # A digest derived from the key, so a session can tell whether the key it holds is current.
      t.string :key_check, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'
    end

    create_table :webauthn_unlock_wraps do |t|
      t.references :unlock_key, null: false, comment: 'sensitive=false',
                                foreign_key: { on_delete: :cascade }
      t.references :webauthn_configuration, null: false, comment: 'sensitive=false',
                                            foreign_key: { on_delete: :cascade },
                                            index: { unique: true }
      t.text :encrypted_key, null: false, comment: 'sensitive=true'
      t.timestamps comment: 'sensitive=false'
    end
  end
end
