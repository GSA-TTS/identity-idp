# frozen_string_literal: true

module Api
  module Internal
    module App
      # What the native app's requests about account alerts have in common: the feature is on, the
      # person is fully signed in, and each answer carries the CSRF token for the next request.
      class BaseController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern

        check_or_render_not_found -> { IdentityConfig.store.native_app_push_enabled }

        before_action :render_unauthorized, unless: :signed_in_fully?

        after_action :add_csrf_token_header_to_response

        respond_to :json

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
