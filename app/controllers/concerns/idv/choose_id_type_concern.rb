# frozen_string_literal: true

module Idv
  module ChooseIdTypeConcern
    def chosen_id_type
      choose_id_type_form_params[:choose_id_type_preference]
    end

    def passport_chosen?
      Idp::Constants::DocumentTypes::PASSPORT_TYPES.include?(chosen_id_type)
    end

    def set_document_type_requested(multi: false)
      if multi
        dcs = multi_document_capture_session
      else
        dcs = document_capture_session
      end

      case chosen_id_type
      when Idp::Constants::DocumentTypes::PASSPORT
        dcs.request_passport_book!
      when Idp::Constants::DocumentTypes::PASSPORT_CARD
        dcs.request_passport_card!
      when Idp::Constants::DocumentTypes::MDL
        dcs.request_mdl!
      when *Idp::Constants::DocumentTypes::SUPPORTED_STATE_ID_TYPES
        dcs.request_state_id!
      end
    end

    def choose_id_type_form_params
      params.require(:doc_auth).permit(:choose_id_type_preference)
    end

    def multi_evidence?
      @multi_evidence ||= params.permit(:multi).present? &&
                          params[:multi] == 'true'
    end

    def multi_document_capture_session
      @multi_document_capture_session ||= begin
        if idv_session.multi_document_capture_session_uuid.present?
          DocumentCaptureSession.find_by(uuid: idv_session.multi_document_capture_session_uuid)
        else
          dcs = DocumentCaptureSession.create(
            user_id: current_user.id,
            issuer: sp_session[:issuer],
            doc_auth_vendor: Idp::Constants::Vendors::SOCURE,
            requested_at: Time.zone.now,
          )
          idv_session.multi_document_capture_session_uuid = dcs.uuid
          dcs
        end
      end
    end

    def selected_id_type
      return :state_id_card if document_capture_session.state_id_requested?
      return :passport if document_capture_session.passport_book_requested?
      return :mobile_drivers_license if document_capture_session.mdl_requested?
    end

    def dos_passport_api_healthy?(
      analytics:,
      step:,
      endpoint: IdentityConfig.store.dos_passport_composite_healthcheck_endpoint
    )
      return true if endpoint.blank?

      Rails.cache.fetch(
        endpoint,
        expires_in: IdentityConfig.store.dos_passport_healthcheck_cache_expiration_seconds,
      ) do
        request = DocAuth::Dos::Requests::HealthCheckRequest.new(endpoint:)
        response = request.fetch(analytics, context_analytics: { step: })
        response.success?
      end
    end

    def locals_attrs(presenter:, form_submit_url: nil, show_verify_in_person: false)
      {
        presenter:,
        form_submit_url:,
        disable_passports: disable_passports?,
        auto_check_value:,
        passport_cards_enabled: true,
        mdl_enabled: mdl_enabled?,
        disable_mdl: mdl_disabled?,
        show_verify_in_person:,
        multi_state_id_disabled: multi_state_id_disabled?,
        multi_passport_disabled: multi_passport_disabled?,
        multi_mdl_disabled: multi_mdl_disabled?,
        multi_passport_card_disabled: multi_passport_card_disabled?,
      }
    end

    def auto_check_value
      case document_capture_session.document_type_requested
      when Idp::Constants::DocumentTypes::MDL
        if mdl_disabled?
          :state_id_card
        else
          :mobile_drivers_license
        end
      when *Idp::Constants::DocumentTypes::SUPPORTED_STATE_ID_TYPES
        :state_id_card
      when Idp::Constants::DocumentTypes::PASSPORT
        if disable_passports?
          :state_id_card
        else
          :passport
        end
      when Idp::Constants::DocumentTypes::PASSPORT_CARD
        if disable_passports?
          :state_id_card
        else
          :passport_card
        end
      else
        :state_id_card
      end
    end

    def disable_passports?
      !passports_enabled? ||
        params.permit(:passports)[:passports].present?
    end

    def passports_enabled?
      IdentityConfig.store.doc_auth_passports_enabled
    end

    def mdl_enabled?
      document_capture_session.mdl_enabled &&
        !document_capture_session.document_images_sharing_allowed?
    end

    def mdl_disabled?
      params.permit(:disable_mdl)[:disable_mdl].present?
    end

    def multi_state_id_disabled?
      multi_evidence? && document_capture_session.state_id_requested?
    end

    def multi_passport_disabled?
      multi_evidence? && document_capture_session.passport_book_requested?
    end

    def multi_mdl_disabled?
      multi_evidence? && document_capture_session.mdl_requested?
    end

    def multi_passport_card_disabled?
      multi_evidence? && document_capture_session.passport_card_requested?
    end
  end
end
