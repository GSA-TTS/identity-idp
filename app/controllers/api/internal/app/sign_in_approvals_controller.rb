# frozen_string_literal: true

module Api
  module Internal
    module App
      # The phone's side of approving a sign-in on a computer. The app shows who is asking, and the
      # person types the number from the computer and unlocks a passkey.
      class SignInApprovalsController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern
        include ReauthenticationRequiredConcern

        check_or_render_not_found -> { IdentityConfig.store.sign_in_approval_enabled }

        before_action :require_sign_in
        # Turning it on adds a way to sign in.
        before_action :require_recent_second_factor, only: :update
        before_action :find_approval_request, only: [:approve, :deny]

        after_action :add_csrf_token_header_to_response

        respond_to :json

        def show
          @approval_request = current_user.sign_in_approval_requests.pending.first if enabled?

          render json: { enabled: enabled?, request: (request_json if approval_request) }
        end

        # Turns approving on or off for the account.
        def update
          enabled = params[:enabled] == true
          if enabled && platform_passkeys.empty?
            return render json: { error: 'no_passkey' }, status: :unprocessable_content
          end

          change_setting(enabled) if enabled != enabled?
          show
        end

        def approve
          form = SignInApprovalForm.new(
            user: current_user,
            approval_request:,
            number: params[:number],
            protocol: request.protocol,
            **credential_params,
          )
          result = form.submit
          analytics.sign_in_approval_answered(answer: 'approve', **result)

          if result.success?
            render json: { status: approval_request.status }
          else
            render json: {
              error: result.first_error_message,
              status: approval_request.status,
              tries_left: approval_request.tries_left,
            }, status: :unprocessable_content
          end
        end

        def deny
          success = approval_request.deny!
          analytics.sign_in_approval_answered(
            answer: 'deny', success:, issuer: approval_request.issuer,
          )

          render json: { status: approval_request.status }
        end

        private

        attr_reader :approval_request

        def find_approval_request
          @approval_request = current_user.sign_in_approval_requests.find_by(uuid: params[:id])
          render_not_found if approval_request.nil?
        end

        def enabled?
          ::TwoFactorAuthentication::SignInApprovalPolicy.new(current_user).enabled?
        end

        def change_setting(enabled)
          current_user.update!(sign_in_approval_enabled_at: (Time.zone.now if enabled))
          current_user.sign_in_approval_requests.pending.each(&:cancel!) if !enabled

          create_user_event(enabled ? :sign_in_approval_enabled : :sign_in_approval_disabled)
          PushNotification::HttpPush.deliver(
            PushNotification::RecoveryInformationChangedEvent.new(user: current_user),
          )
          analytics.sign_in_approval_setting_changed(enabled:)
        end

        # What the app shows the person. It leaves out the number, or someone could approve a
        # sign-in on a computer they can't see.
        def request_json
          device = approval_request.device&.decorate
          {
            id: approval_request.uuid,
            service: ServiceProvider.find_by(issuer: approval_request.issuer)&.display_name,
            browser: device&.nice_name,
            location: device&.last_location,
            requested_at: approval_request.created_at,
            expires_at: approval_request.expires_at,
            public_key:,
          }
        end

        # PublicKeyCredentialRequestOptionsJSON from the WebAuthn standard, which the app gives to
        # the phone's passkey API as it is.
        def public_key
          {
            challenge: approval_request.webauthn_challenge,
            rpId: WebauthnVerificationForm.domain_name,
            allowCredentials: platform_passkeys.map do |passkey|
              { type: 'public-key', id: base64url(passkey.credential_id) }
            end,
            userVerification: 'required',
          }
        end

        def platform_passkeys
          MfaContext.new(current_user).webauthn_platform_configurations
        end

        # AuthenticationResponseJSON, as the phone's passkey API answers. The form takes base64.
        def credential_params
          credential = params.permit(
            credential: [:id, response: %i[authenticatorData clientDataJSON signature]],
          )[:credential]
          {
            credential_id: base64(credential&.dig(:id)),
            authenticator_data: base64(credential&.dig(:response, :authenticatorData)),
            client_data_json: base64(credential&.dig(:response, :clientDataJSON)),
            signature: base64(credential&.dig(:response, :signature)),
          }
        end

        def base64url(base64)
          Base64.urlsafe_encode64(Base64.decode64(base64), padding: false)
        end

        def base64(base64url)
          Base64.strict_encode64(Base64.urlsafe_decode64(base64url.to_s))
        rescue ArgumentError
          nil
        end

        def require_sign_in
          return if user_fully_authenticated? && !session_total_duration_expired?
          render_unauthorized
        end

        def require_recent_second_factor
          render_unauthorized if !recently_authenticated_2fa?
        end

        def render_unauthorized
          render json: { error: 'Unauthorized' }, status: :unauthorized
        end
      end
    end
  end
end
