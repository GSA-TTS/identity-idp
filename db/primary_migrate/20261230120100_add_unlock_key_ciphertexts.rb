# frozen_string_literal: true

class AddUnlockKeyCiphertexts < ActiveRecord::Migration[8.1]
  def change
    add_column :profiles, :encrypted_pii_unlock_key_multi_region, :text, comment: 'sensitive=true'
    add_column :site_keys, :encrypted_private_key_unlock_key, :text, comment: 'sensitive=true'
  end
end
