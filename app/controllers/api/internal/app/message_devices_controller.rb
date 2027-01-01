# frozen_string_literal: true

module Api
  module Internal
    module App
      # Lets the app on a person's phone register the key that an agency seals messages to.
      class MessageDevicesController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern
        include ReauthenticationRequiredConcern

        check_or_render_not_found -> { IdentityConfig.store.agency_messages_enabled }

        # Whoever adds a key can read what the agency sends from then on, so this needs the same
        # recent sign-in as adding a way to sign in.
        before_action :render_unauthorized, unless: :recently_authenticated_2fa?

        after_action :add_csrf_token_header_to_response

        respond_to :json

        def create
          form = AgencyMessageDeviceForm.new(user: current_user, **device_params)
          result = form.submit
          analytics.agency_message_device_registered(**result)

          if result.success?
            render json: { device_id: form.device.uuid }, status: :created
          else
            render json: { error: result.first_error_message }, status: :unprocessable_content
          end
        end

        def destroy
          device = current_user.agency_message_devices.find_by(uuid: params[:id])
          return render_not_found if device.nil?

          device.destroy!
          analytics.agency_message_device_removed(issuer: device.issuer, device_id: device.uuid)
          head :no_content
        end

        private

        def device_params
          permitted = params.permit(:agency, key: %i[kty crv x y])
          { agency: permitted[:agency], key: permitted[:key]&.to_h }
        end

        def render_unauthorized
          render json: { error: 'Unauthorized' }, status: :unauthorized
        end
      end
    end
  end
end
