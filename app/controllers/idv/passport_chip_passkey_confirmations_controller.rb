# frozen_string_literal: true

module Idv
  # In the browser where the person is signed in: adds the passkey their phone
  # made during the hand-off to their account, or throws it away. This is the
  # step that ties the passkey to someone who has authenticated.
  class PassportChipPasskeyConfirmationsController < ApplicationController
    include RenderConditionConcern
    include Idv::AvailabilityConcern
    include IdvStepConcern
    include ReauthenticationRequiredConcern

    check_or_render_not_found -> do
      FeatureManagement.passport_chip_in_app_enabled? &&
        IdentityConfig.store.passport_chip_passkey_enabled
    end

    before_action :confirm_signed_in_recently, only: :update

    def update
      success = pending.present? && pending.add_to(
        current_user, default_name: DeviceName.from_user_agent(request.user_agent)
      )
      if success
        PassportChip::PendingPasskey.discard(uuid)
        send_mfa_added_email(event_type: :webauthn_platform_added)
      end
      analytics.idv_passport_chip_passkey_confirmed(success:)

      render json: { added: success }, status: success ? :ok : :unprocessable_content
    end

    def destroy
      PassportChip::PendingPasskey.discard(uuid)
      analytics.idv_passport_chip_passkey_confirmed(success: false, declined: true)

      render json: { added: false }
    end

    private

    # Adding a way to sign in asks for a recent second factor, as it does on the
    # account pages. The passkey keeps waiting, so it can be confirmed after one.
    def confirm_signed_in_recently
      return if recently_authenticated_2fa?
      render json: { added: false, error: 'reauthentication_required' }, status: :unauthorized
    end

    def uuid
      idv_session.document_capture_session_uuid
    end

    def pending
      return @pending if defined?(@pending)
      @pending = uuid.present? ? PassportChip::PendingPasskey.for(uuid) : nil
    end
  end
end
