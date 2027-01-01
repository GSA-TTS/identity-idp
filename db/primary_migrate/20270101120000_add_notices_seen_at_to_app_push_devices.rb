# frozen_string_literal: true

class AddNoticesSeenAtToAppPushDevices < ActiveRecord::Migration[8.1]
  def change
    add_column :app_push_devices, :notices_seen_at, :datetime, comment: 'sensitive=false'
  end
end
