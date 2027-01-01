# frozen_string_literal: true

class CreateRepresentativeGrants < ActiveRecord::Migration[8.1]
  def change
    create_table :representative_grants do |t|
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.references :representative, null: false, foreign_key: { to_table: :users },
                                    comment: 'sensitive=false'
      t.references :person, foreign_key: { to_table: :users }, comment: 'sensitive=false'
      t.string :encrypted_representative_name, null: false, comment: 'sensitive=true'
      t.string :encrypted_person_name, comment: 'sensitive=true'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.string :scopes, null: false, array: true, comment: 'sensitive=false'
      t.string :code_fingerprint, comment: 'sensitive=true'
      t.datetime :approved_at, comment: 'sensitive=false'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.datetime :ended_at, comment: 'sensitive=false'

      t.timestamps comment: 'sensitive=false'
    end

    add_index :representative_grants, :uuid, unique: true
    add_index :representative_grants, :code_fingerprint, unique: true
  end
end
