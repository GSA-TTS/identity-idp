# frozen_string_literal: true

# The roster of an agency's employees whom the agency authorized, in the Partner
# Portal, to verify people in person, and the verifications they start. A
# verification holds no personal data: what the document says is kept
# encrypted in Redis only until proofing starts.
class CreateVerifierAgents < ActiveRecord::Migration[8.1]
  def change
    create_table :verifier_agents do |t|
      t.string :dashboard_id, null: false, comment: 'sensitive=false'
      t.string :team_uuid, null: false, comment: 'sensitive=false'
      t.bigint :agency_id, comment: 'sensitive=false'
      t.bigint :user_id, comment: 'sensitive=false'
      t.string :name, null: false, comment: 'sensitive=true'
      t.string :location_id, null: false, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.date :trained_on, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index :dashboard_id, unique: true
      t.index :team_uuid
      t.index :user_id
    end

    create_table :verifier_agent_verifications do |t| # rubocop:disable Metrics/BlockLength
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.bigint :verifier_agent_id, null: false, comment: 'sensitive=false'
      t.bigint :agent_user_id, null: false, comment: 'sensitive=false'
      t.bigint :subject_user_id, comment: 'sensitive=false'
      t.bigint :agency_id, comment: 'sensitive=false'
      t.string :location_id, null: false, comment: 'sensitive=false'
      t.string :status, null: false, comment: 'sensitive=false'
      t.string :consent_code_fingerprint, comment: 'sensitive=false'
      t.datetime :consent_expires_at, comment: 'sensitive=false'
      t.datetime :consented_at, comment: 'sensitive=false'
      t.string :document_type, comment: 'sensitive=false'
      t.string :document_issuer, comment: 'sensitive=false'
      t.date :document_expires_on, comment: 'sensitive=false'
      t.datetime :evidence_verified_at, comment: 'sensitive=false'
      t.string :attestation_statement, comment: 'sensitive=false'
      t.datetime :attested_at, comment: 'sensitive=false'
      t.bigint :attestation_webauthn_configuration_id, comment: 'sensitive=false'
      t.string :verification_pathway, comment: 'sensitive=false'
      t.string :comparison_method, comment: 'sensitive=false'
      t.string :attendance, comment: 'sensitive=false'
      t.datetime :fraud_flagged_at, comment: 'sensitive=false'
      t.string :fraud_flag_reason, comment: 'sensitive=false'
      t.date :agent_trained_on, comment: 'sensitive=false'
      t.string :risk_signals, array: true, default: [], null: false, comment: 'sensitive=false'
      t.bigint :document_capture_session_id, comment: 'sensitive=false'
      t.string :failure_reason, comment: 'sensitive=false'
      t.datetime :completed_at, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'

      t.index :uuid, unique: true
      t.index :consent_code_fingerprint, unique: true
      t.index :verifier_agent_id
      t.index :agent_user_id
      t.index :subject_user_id
    end
  end
end
