# frozen_string_literal: true

class AddSignInApprovalEnabledAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :sign_in_approval_enabled_at, :datetime, comment: 'sensitive=false'
  end
end
