# frozen_string_literal: true

module Api
  module App
    # Starts a wallet or passport check for someone who opened the native app on its own: no website
    # sent them, and they have no account yet. The checks are the ones a hand-off from the website
    # uses, Idv::DigitalIdPresentationsController and Idv::PassportChipReadsController.
    #
    # Like those, this takes a verified app attestation over the request in place of a CSRF token.
    class DigitalIdSessionsController < ApplicationController
      include RenderConditionConcern
      include Idv::PassportChipApiConcern
      include Idv::CaptureWithoutAccountConcern

      prepend_before_action :skip_session_expiration
      skip_before_action :verify_authenticity_token, only: :create

      check_or_render_not_found -> { IdentityConfig.store.native_app_digital_id_sessions_enabled }
      before_action :confirm_available
      before_action :confirm_app_version
      before_action :confirm_attested
      before_action :confirm_consent_given
      before_action :confirm_not_rate_limited

      respond_to :json

      def create
        capture_session = DocumentCaptureSession.create!(requested_at: Time.zone.now)
        hold_capture_session(
          capture_session, app_key_id: attested_key_id, consent_given_at: Time.zone.now
        )
        analytics.app_digital_id_session_started(success: true)

        render json: {
          document_capture_session_uuid: capture_session.uuid,
          expires_in: IdentityConfig.store.doc_capture_request_valid_for_minutes.minutes.to_i,
        }, status: :created
      end

      private

      def passport_chip_api_available?
        FeatureManagement.digital_id_in_app_enabled? ||
          FeatureManagement.passport_chip_in_app_enabled?
      end

      def confirm_attested
        return if app_attested?
        refuse(:attestation, :forbidden)
      end

      # The website asks with a checkbox before it looks at an ID. The app asks before it starts a
      # check. Only a JSON true is a yes.
      def confirm_consent_given
        return if params[:consent_given] == true
        refuse(:consent_required, :unprocessable_content)
      end

      def confirm_not_rate_limited
        return if !phone_rate_limiter(attested_key_id).limited?
        refuse(:rate_limited, :too_many_requests)
      end

      def refuse(error, status)
        analytics.app_digital_id_session_started(success: false, error:)
        render json: { error: }, status:
      end
    end
  end
end
