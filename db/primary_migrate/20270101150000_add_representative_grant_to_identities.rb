# frozen_string_literal: true

class AddRepresentativeGrantToIdentities < ActiveRecord::Migration[8.1]
  def change
    add_column :identities, :representative_grant_id, :bigint, comment: 'sensitive=false'
    add_column :representative_grants, :last_used_at, :datetime, comment: 'sensitive=false'
  end
end
