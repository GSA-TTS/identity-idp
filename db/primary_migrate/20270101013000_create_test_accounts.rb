class CreateTestAccounts < ActiveRecord::Migration[8.1]
  def change
    # No foreign key to users: the record of who was enrolled outlives the account.
    create_table :test_accounts do |t|
      t.bigint :user_id, null: false, comment: 'sensitive=false'
      t.string :identity_key, null: false, comment: 'sensitive=false'
      t.string :owner, null: false, comment: 'sensitive=true'
      t.string :enrolled_by, null: false, comment: 'sensitive=true'
      t.string :reason, null: false, comment: 'sensitive=true'
      t.datetime :expires_at, null: false, comment: 'sensitive=false'
      t.datetime :revoked_at, comment: 'sensitive=false'
      t.timestamps comment: 'sensitive=false'
    end

    add_index :test_accounts, :user_id, unique: true
  end
end
