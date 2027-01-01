# frozen_string_literal: true

module Api
  module Internal
    module App
      class PushDevicesController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern

        check_or_render_not_found -> { IdentityConfig.store.native_app_push_enabled }

        before_action :render_unauthorized, unless: :signed_in_fully?

        after_action :add_csrf_token_header_to_response

        respond_to :json

        def update
          form = AppPushDeviceForm.new(
            user: current_user,
            device: current_user.devices.find_by(cookie_uuid: cookies[:device]),
          )
          result = form.submit(**device_params)
          analytics.app_push_device_registered(**result)

          if result.success?
            render json: { registered: true, kinds: form.kinds, previews: form.previews }
          else
            render json: { error: 'invalid_device' }, status: :unprocessable_content
          end
        end

        def destroy
          removed = current_user.app_push_devices.where(token: params[:token].to_s).destroy_all
          analytics.app_push_device_removed(count: removed.count, source: 'app')

          render json: { registered: false }
        end

        private

        def device_params
          permitted = params.permit(
            :platform, :token, :environment, :previews, :previous, kinds: []
          )
          {
            platform: permitted[:platform],
            token: permitted[:token],
            kinds: permitted[:kinds],
            environment: permitted[:environment],
            previews: permitted[:previews],
            previous: permitted[:previous],
          }
        end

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
