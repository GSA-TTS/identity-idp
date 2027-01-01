# frozen_string_literal: true

class CreateSignInApprovalRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :sign_in_approval_requests do |t|
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.bigint :user_id, null: false, comment: 'sensitive=false'
      t.bigint :device_id, comment: 'sensitive=false'
      t.string :issuer, comment: 'sensitive=false'
      t.string :status, null: false, comment: 'sensitive=false'
      t.string :number_fingerprint, null: false, comment: 'sensitive=true'
      t.string :webauthn_challenge, null: false, comment: 'sensitive=true'
      t.integer :wrong_number_count, null: false, default: 0, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'

      t.timestamps comment: 'sensitive=false'
    end

    add_index :sign_in_approval_requests, :uuid, unique: true
    add_index :sign_in_approval_requests, :user_id
    add_index :sign_in_approval_requests,
              :user_id,
              unique: true,
              where: "status = 'pending'",
              name: 'index_sign_in_approval_requests_on_pending_user_id'
    add_index :sign_in_approval_requests, :expires_at
  end
end
