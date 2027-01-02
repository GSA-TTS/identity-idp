class CreateAppPushDevices < ActiveRecord::Migration[8.1]
  def change
    create_table :app_push_devices do |t|
      t.references :user, null: false, foreign_key: true, comment: 'sensitive=false'
      t.references :device, foreign_key: true, comment: 'sensitive=false'
      t.string :platform, null: false, comment: 'sensitive=false'
      t.string :environment, null: false, comment: 'sensitive=false'
      t.string :token, null: false, comment: 'sensitive=true'
      t.string :kinds, null: false, array: true, default: [], comment: 'sensitive=false'
      t.boolean :previews, null: false, default: false, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'
    end

    add_index :app_push_devices, :token, unique: true
  end
end
