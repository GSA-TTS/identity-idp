# frozen_string_literal: true

module Idv
  module Incode
    class DocumentCaptureController < ApplicationController
      include Idv::AvailabilityConcern
      include IdvStepConcern
      include DocumentCaptureConcern
      include StepIndicatorConcern
      include RenderConditionConcern
      include DocAuthVendorConcern

      check_or_render_not_found -> { IdentityConfig.store.incode_enabled }

      before_action :confirm_not_rate_limited, except: :update
      before_action :confirm_step_allowed
      before_action :update_doc_auth_vendor, only: :show
      before_action :override_csp_to_allow_incode, only: :show
      before_action -> do
        redirect_to_correct_vendor(Idp::Constants::Vendors::INCODE, in_hybrid_mobile: false)
      end, only: :show

      def show
        analytics.idv_doc_auth_document_capture_visited(**analytics_arguments)

        Funnel::DocAuth::RegisterStep.new(current_user.id, sp_session[:issuer])
          .call('incode_document_capture', :view, true)

        session_response = DocAuth::Incode::Requests::SessionStartRequest.new(
          document_capture_session_uuid: document_capture_session_uuid,
          user_uuid: current_user.uuid,
        ).fetch

        unless session_response[:success] && session_response[:token].present?
          flash[:error] = I18n.t('doc_auth.errors.general.network_error')
          redirect_to idv_choose_id_type_url
          return
        end

        # Persist the interview id + session token so #update can fetch the
        # processed result back from Incode once the WebSDK finishes capture.
        idv_session.incode_interview_id = session_response[:interview_id]
        idv_session.incode_session_token = session_response[:token]

        render :show, locals: extra_view_variables(
          incode_session_token: session_response[:token],
          incode_interview_id: session_response[:interview_id],
        )
      end

      def update
        clear_future_steps!
        idv_session.redo_document_capture = nil # done with this redo
        # Not used in standard flow, here for data consistency with hybrid flow.
        document_capture_session.confirm_ocr

        # Passport submissions (LG-18055) are handled by the existing stored-result
        # path; this synchronous OCR + AAMVA pipeline only applies to state IDs.
        fetch_and_store_incode_result if document_capture_session.state_id_requested?

        # The Incode session token is a short-lived bearer credential; drop it from
        # the session as soon as we're done fetching so it doesn't linger through IdV.
        idv_session.incode_interview_id = nil
        idv_session.incode_session_token = nil

        result = handle_stored_result
        analytics.idv_doc_auth_document_capture_submitted(**result.to_h.merge(analytics_arguments))

        Funnel::DocAuth::RegisterStep.new(current_user.id, sp_session[:issuer])
          .call('incode_document_capture', :update, true)

        if result.success?
          redirect_to idv_ssn_url
        else
          redirect_to idv_incode_document_capture_url
        end
      end

      def self.step_info
        Idv::StepInfo.new(
          key: :incode_document_capture,
          controller: self,
          next_steps: [:ssn, :ipp_state_id, :ipp_choose_id_type],
          preconditions: ->(idv_session:, user:) do
            idv_session.standard_flow_document_capture_eligible? &&
              Idv::DocumentCaptureController.ensure_choose_id_type_completed(
                idv_session: idv_session,
                user: user,
              )
          end,
          undo_step: ->(idv_session:, user:) do
            idv_session.pii_from_doc = nil
            idv_session.invalidate_in_person_pii_from_user!
            idv_session.had_barcode_attention_error = nil
            idv_session.had_barcode_read_failure = nil
            idv_session.selfie_check_performed = nil
            idv_session.source_check_vendor = nil
            idv_session.aamva_verified_attributes = nil
            idv_session.incode_interview_id = nil
            idv_session.incode_session_token = nil
          end,
        )
      end

      private

      # Fetch the processed document result back from Incode, validate the PII,
      # run U.S. state IDs through AAMVA, and store the result for the session.
      # Mirrors the synchronous Socure/TrueID (ApiImageUploadForm) pipeline.
      def fetch_and_store_incode_result
        client_response = DocAuth::Incode::DocumentCaptureClient.new(
          interview_id: idv_session.incode_interview_id,
          session_token: idv_session.incode_session_token,
        ).fetch

        unless client_response.success?
          return store_failed_incode_result(
            client_response:,
            errors: client_response.errors,
            doc_auth_success: false,
          )
        end

        doc_pii_response = validate_pii_from_doc(client_response)
        unless doc_pii_response.success?
          return store_failed_incode_result(
            client_response:,
            errors: { pii_validation: 'failed' },
          )
        end

        aamva_response = validate_aamva(doc_pii_response.pii_from_doc)
        if aamva_response && !aamva_response.success?
          return store_failed_incode_result(
            client_response:,
            errors: aamva_response.errors,
            aamva_status: :failed,
          )
        end

        document_capture_session.store_result_from_response(
          client_response, aamva_response:, attempt: submit_attempts
        )
      end

      def store_failed_incode_result(client_response:, errors:, doc_auth_success: true,
                                     aamva_status: :not_processed)
        document_capture_session.store_failed_auth_data(
          doc_auth_success:,
          selfie_status: client_response.selfie_status,
          errors:,
          front_image_fingerprint: nil,
          back_image_fingerprint: nil,
          passport_image_fingerprint: nil,
          selfie_image_fingerprint: nil,
          aamva_status:,
          attempt: submit_attempts,
        )
      end

      def validate_pii_from_doc(client_response)
        response = Idv::DocPiiForm.new(
          pii: client_response.pii_from_doc.to_h,
          attention_with_barcode: client_response.attention_with_barcode?,
        ).submit

        analytics.idv_doc_auth_submitted_pii_validation(
          **response.to_h.merge(
            submit_attempts:,
            remaining_submit_attempts:,
            flow_path:,
            liveness_checking_required: resolved_authn_context_result.facial_match?,
            document_type_received: client_response.pii_from_doc.document_type_received,
          ),
        )

        response
      end

      def validate_aamva(pii)
        return unless document_capture_session.state_id_requested?

        aamva_verifier.call(
          applicant_pii: to_aamva_applicant_pii(pii),
          current_sp:,
          ipp_enrollment_in_progress: false,
          timer: JobHelpers::Timer.new,
          analytics:,
        ).to_doc_auth_response
      end

      # AAMVA expects the date fields as ISO 8601 strings, not Date objects;
      # mirrors SocureDocvResultsJob#to_aamva_applicant_pii.
      def to_aamva_applicant_pii(pii)
        pii.merge(
          dob: pii[:dob]&.iso8601,
          state_id_expiration: pii[:state_id_expiration]&.iso8601,
          state_id_issued: pii[:state_id_issued]&.iso8601,
          uuid: current_user.uuid,
          uuid_prefix: current_sp&.app_id,
        )
      end

      def aamva_verifier
        DocAuth::Aamva::Verifier.new
      end

      def submit_attempts
        rate_limiter&.attempts
      end

      def remaining_submit_attempts
        rate_limiter&.remaining_count
      end

      def rate_limiter
        @rate_limiter ||= RateLimiter.new(
          user: current_user,
          rate_limit_type: :idv_doc_auth,
        )
      end

      def extra_view_variables(incode_session_token:, incode_interview_id: nil)
        {
          id_type: document_type_requested,
          incode_api_url: IdentityConfig.store.incode_api_url,
          incode_sdk_url: IdentityConfig.store.incode_sdk_url,
          incode_flow_id: IdentityConfig.store.incode_flow_id,
          incode_interview_id: incode_interview_id,
          incode_session_token: incode_session_token,
          update_url: idv_incode_document_capture_update_url,
        }
      end

      def analytics_arguments
        {
          flow_path: flow_path,
          step: 'incode_document_capture',
          analytics_id: 'Doc Auth',
          redo_document_capture: idv_session.redo_document_capture,
          skip_hybrid_handoff: idv_session.skip_hybrid_handoff,
          liveness_checking_required: resolved_authn_context_result.facial_match?,
          selfie_check_required: resolved_authn_context_result.facial_match?,
          pii_like_keypaths: [[:pii]],
        }.merge(ab_test_analytics_buckets)
      end

      INCODE_WASM_CDN_URL = 'https://d3vv997wtl2myz.cloudfront.net'

      INCODE_CSP_CONNECT_SOURCES = [
        'blob:',
        'data:',
        INCODE_WASM_CDN_URL,
        'https://*.incode.com',
        'https://*.incodesmile.com',
        'https://api.ipify.org',
        'https://cdn.i18nexus.com',
        'https://featureassets.org',
        'https://prodregistryv2.org',
      ].freeze

      INCODE_CSP_SCRIPT_SOURCES = [
        INCODE_WASM_CDN_URL,
        'https://static.opentok.com',
      ].freeze

      def override_csp_to_allow_incode
        policy = current_content_security_policy
        request.content_security_policy_nonce_directives =
          request.content_security_policy_nonce_directives.without('style-src')
        api_origin = extract_origin(IdentityConfig.store.incode_api_url)
        sdk_origin = extract_origin(IdentityConfig.store.incode_sdk_url)
        policy.connect_src(
          *[policy.connect_src, api_origin, sdk_origin, INCODE_CSP_CONNECT_SOURCES]
            .flatten.compact.uniq,
        )
        policy.script_src(
          *[policy.script_src, sdk_origin, INCODE_CSP_SCRIPT_SOURCES, :unsafe_eval]
            .flatten.compact.uniq,
        )
        policy.style_src(*[policy.style_src, :unsafe_inline].flatten.compact.uniq)
        policy.img_src(
          *[policy.img_src, 'blob:', 'data:', sdk_origin, INCODE_WASM_CDN_URL]
            .flatten.compact.uniq,
        )
        policy.media_src(*[policy.media_src, 'blob:', 'mediastream:'].flatten.compact.uniq)
        policy.worker_src(*[policy.worker_src, :self, 'blob:'].flatten.compact.uniq)
        request.content_security_policy = policy
      end

      def extract_origin(url)
        return nil if url.blank?

        uri = URI.parse(url)
        return nil if uri.scheme.blank? || uri.host.blank?

        "#{uri.scheme}://#{uri.host}#{":#{uri.port}" if uri.port != uri.default_port}"
      rescue URI::InvalidURIError
        nil
      end
    end
  end
end
