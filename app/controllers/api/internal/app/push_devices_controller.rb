# frozen_string_literal: true

module Api
  module Internal
    module App
      class PushDevicesController < BaseController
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
      end
    end
  end
end
