# frozen_string_literal: true

module Api
  module Internal
    module App
      # The agencies a person can let send messages to their phone, for the app's settings.
      class MessageAgenciesController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern

        check_or_render_not_found -> { IdentityConfig.store.agency_messages_enabled }

        before_action :render_unauthorized, unless: :signed_in_fully?

        # For registering the phone, which comes next
        after_action :add_csrf_token_header_to_response

        respond_to :json

        def index
          agencies = AgencyMessageSender.for_user(current_user).map do |sender|
            { id: sender.issuer, name: sender.name, key: sender.key }
          end
          render json: { agencies: }
        end

        private

        def signed_in_fully?
          user_fully_authenticated? && !session_total_duration_expired?
        end

        def render_unauthorized
          render json: { error: 'Unauthorized' }, status: :unauthorized
        end
      end
    end
  end
end
