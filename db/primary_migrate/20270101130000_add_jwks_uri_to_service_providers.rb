# frozen_string_literal: true

class AddJwksUriToServiceProviders < ActiveRecord::Migration[8.1]
  def change
    add_column :service_providers, :jwks_uri, :string, comment: 'sensitive=false'
  end
end
