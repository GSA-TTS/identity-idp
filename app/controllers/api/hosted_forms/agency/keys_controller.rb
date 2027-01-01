# frozen_string_literal: true

module Api
  module HostedForms
    module Agency
      # The Partner Portal sends an agency's public keys here whenever they change.
      class KeysController < ApplicationController
        include HostedFormsAgencyConcern

        before_action :require_partner_portal

        def update
          result = HostedFormKeysForm.new(
            agency:,
            current: key_params(:current),
            spare: key_params(:spare),
          ).submit

          analytics.hosted_form_keys_updated(**result)
          if result.success?
            render json: { keys: agency.keys.map { |key| key.slice('kid', 'role') } }
          else
            render_error('invalid', :unprocessable_content, errors: result.errors)
          end
        end

        private

        # Everything that was sent, so that a private key among it is refused out loud.
        def key_params(role)
          params.permit(role => {})[role].to_h
        end
      end
    end
  end
end
