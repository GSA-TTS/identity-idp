# frozen_string_literal: true

class CreateAgencyMessageDevices < ActiveRecord::Migration[8.1]
  def change
    create_table :agency_message_devices do |t|
      t.string :uuid, null: false, comment: 'sensitive=false'
      t.references :user, null: false, foreign_key: true, index: false, comment: 'sensitive=false'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.jsonb :public_key, null: false, comment: 'sensitive=false'
      t.string :key_thumbprint, null: false, comment: 'sensitive=false'

      t.timestamps comment: 'sensitive=false'
    end

    add_index :agency_message_devices, :uuid, unique: true
    add_index :agency_message_devices, :key_thumbprint, unique: true
    add_index :agency_message_devices, [:user_id, :issuer]
  end
end
