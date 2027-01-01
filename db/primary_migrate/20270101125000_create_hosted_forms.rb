# frozen_string_literal: true

# Forms an agency publishes and people fill in. Answers are sealed to the agency on the person's own
# device, so the sealed columns hold text Login.gov can't read, and hold it only until the agency
# confirms that it has a copy.
class CreateHostedForms < ActiveRecord::Migration[8.1]
  def change
    create_table :hosted_forms do |t|
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.datetime :retired_at, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index :uuid, unique: true
      t.index :issuer
    end

    create_table :hosted_form_versions do |t|
      t.bigint :hosted_form_id, null: false, comment: 'sensitive=false'
      t.integer :number, null: false, comment: 'sensitive=false'
      t.string :name, null: false, comment: 'sensitive=false'
      t.text :definition, null: false, comment: 'sensitive=false'
      t.string :acr_values, null: false, comment: 'sensitive=false'
      t.string :prefill, array: true, default: [], null: false, comment: 'sensitive=false'
      t.integer :retention_days, null: false, comment: 'sensitive=false'
      t.boolean :sign_in_again, default: false, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index %i[hosted_form_id number], unique: true
    end

    create_table :hosted_form_keys do |t|
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.string :role, null: false, comment: 'sensitive=false'
      t.jsonb :sealing_jwk, null: false, comment: 'sensitive=false'
      t.jsonb :signing_jwk, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index %i[issuer role], unique: true
    end

    create_table :hosted_form_submissions do |t| # rubocop:disable Metrics/BlockLength
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.bigint :hosted_form_version_id, null: false, comment: 'sensitive=false'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.bigint :user_id, comment: 'sensitive=false'
      t.string :subject, null: false, comment: 'sensitive=false'
      t.string :status, null: false, comment: 'sensitive=false'
      t.string :shared_attributes,
               array: true, default: [], null: false, comment: 'sensitive=false'
      t.datetime :verified_at, comment: 'sensitive=false'
      t.jsonb :agency_keys, null: false, comment: 'sensitive=false'
      t.jsonb :device_jwk, comment: 'sensitive=false'
      t.jsonb :identity_signing_jwk, comment: 'sensitive=false'
      t.jsonb :identity_envelopes, comment: 'sensitive=true'
      t.jsonb :envelopes, comment: 'sensitive=true'
      t.text :statement, comment: 'sensitive=true'
      t.integer :byte_size, comment: 'sensitive=false'
      t.datetime :submitted_at, comment: 'sensitive=false'
      t.datetime :picked_up_at, comment: 'sensitive=false'
      t.datetime :acknowledged_at, comment: 'sensitive=false'
      t.datetime :expired_at, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index :uuid, unique: true
      t.index :hosted_form_version_id
      t.index :user_id
      t.index %i[issuer status submitted_at]
      t.index %i[status expires_at]
    end

    create_table :hosted_form_messages do |t|
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.bigint :hosted_form_submission_id, null: false, comment: 'sensitive=false'
      t.string :sender, null: false, comment: 'sensitive=false'
      t.string :signed_by, null: false, comment: 'sensitive=false'
      t.jsonb :envelopes, comment: 'sensitive=true'
      t.jsonb :copies, comment: 'sensitive=true'
      t.integer :byte_size, null: false, comment: 'sensitive=false'
      t.datetime :collected_at, comment: 'sensitive=false'
      t.datetime :expired_at, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index %i[hosted_form_submission_id uuid], unique: true
      t.index :expires_at
    end
  end
end
