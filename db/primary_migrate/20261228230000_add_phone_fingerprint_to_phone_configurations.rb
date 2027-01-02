# frozen_string_literal: true

class AddPhoneFingerprintToPhoneConfigurations < ActiveRecord::Migration[8.1]
  def change
    add_column :phone_configurations, :phone_fingerprint, :string,
               comment: 'sensitive=true',
               if_not_exists: true
  end
end
