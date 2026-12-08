# frozen_string_literal: true

# A name of record change asserted by an allowed agency, held until the user next signs in and
# confirms it with their password. Verified PII is encrypted with the user's password, so it can't
# be rewritten while they are away; the new name waits here, encrypted with KMS like a GPO letter.
class CreatePendingNameUpdates < ActiveRecord::Migration[8.1]
  def change
    create_table :pending_name_updates do |t|
      t.bigint :user_id, null: false, comment: 'sensitive=false'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.string :jti, null: false, comment: 'sensitive=false'
      t.datetime :occurred_at, null: false, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.text :encrypted_payload, null: false, comment: 'sensitive=true'
      t.timestamps comment: 'sensitive=false'

      t.index :user_id, unique: true
      t.index :expires_at
    end
  end
end
