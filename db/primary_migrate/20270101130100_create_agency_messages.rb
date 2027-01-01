# frozen_string_literal: true

class CreateAgencyMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :agency_messages do |t|
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.references :user, null: false, foreign_key: true, index: false, comment: 'sensitive=false'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.string :recipient, null: false, comment: 'sensitive=false'
      t.string :template, null: false, comment: 'sensitive=false'
      t.string :category, null: false, comment: 'sensitive=false'
      t.string :reference, comment: 'sensitive=false'
      t.string :idempotency_key, null: false, comment: 'sensitive=false'
      t.string :request_digest, null: false, comment: 'sensitive=false'
      t.jsonb :envelopes, null: false, default: {}, comment: 'sensitive=true'
      t.datetime :delivered_at, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'

      t.timestamps comment: 'sensitive=false'
    end

    add_index :agency_messages, :uuid, unique: true
    add_index :agency_messages, [:issuer, :idempotency_key], unique: true
    add_index :agency_messages, [:user_id, :issuer, :created_at]
    add_index :agency_messages, :created_at
  end
end
