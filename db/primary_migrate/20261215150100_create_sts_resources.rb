class CreateStsResources < ActiveRecord::Migration[8.1]
  def change
    create_table :sts_resources do |t|
      t.string :consent_image_uri, null: false, comment: 'sensitive=false'
      t.jsonb :consent_text, null: false, comment: 'sensitive=false'
      t.string :initiate_login_uri, null: false, comment: 'sensitive=false'
      t.string :issuer, null: false, comment: 'sensitive=false'
      t.string :uri, null: false, comment: 'sensitive=false'
      t.string :learn_link, null: false, comment: 'sensitive=false'
      t.string :min_ial, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'
    end

    add_index :sts_resources, :uri, unique: true
    add_index :sts_resources, :issuer
    add_foreign_key :sts_resources, :service_providers, column: :issuer, primary_key: :issuer, validate: false
  end
end
