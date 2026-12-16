# frozen_string_literal: true

module Idv
  module Socure
    class MultiDocumentCaptureController < ApplicationController
      include Idv::AvailabilityConcern
      include IdvStepConcern
      include DocumentCaptureConcern
      include RenderConditionConcern
      include DocAuthVendorConcern

      check_or_render_not_found -> { IdentityConfig.store.socure_docv_enabled }
      check_or_render_not_found -> { IdentityConfig.store.socure_docv_multi_evidence_enabled }

      before_action :confirm_not_rate_limited, except: :update
      before_action -> do
        confirm_not_rate_limited(check_last_submission: true)
      end, only: :update

      before_action :confirm_step_allowed
      # before_action :update_doc_auth_vendor, only: :show
      # before_action -> do
      #   redirect_to_correct_vendor(Idp::Constants::Vendors::SOCURE, in_hybrid_mobile: false)
      # end, only: :show

      def show
        redirect_to idv_choose_id_type_url(multi: true) and return unless already_socured? # or phone step? should be filter in inf_step req

        analytics.idv_doc_auth_document_capture_visited(**analytics_arguments)
        idv_session.socure_docv_wait_polling_started_at = nil

        Funnel::DocAuth::RegisterStep.new(current_user.id, sp_session[:issuer])
          .call('socure_document_capture', :view, true)

        @selfie_check_required = false # resolved_authn_context_result.facial_match?
        @hybrid_flow = false
        @passport_requested = multi_document_capture_session.passport_requested?
        @mdl_requested = multi_document_capture_session.mdl_requested?
        @document_type_requested = multi_document_capture_session.document_type_requested
        @url = multi_document_capture_session.socure_docv_capture_app_url

        return if @url.present?

        # document request
        document_request = DocAuth::Socure::Requests::DocumentRequest.new(
          customer_user_id: current_user.uuid,
          redirect_url: idv_socure_multi_document_capture_update_url, # idv_socure_multi_document_capture_update_url,
          language: I18n.locale,
          liveness_checking_required: false,
          document_capture_session: multi_document_capture_session,
          error_redirect_url: nil,
          previous_reference_id: '97441657-22e2-4e19-adb1-48a3ff770fb0', # document_capture_session.socure_docv_transaction_token,
        )

        timer = JobHelpers::Timer.new
        document_response = timer.time('vendor_request') do
          document_request.fetch
        end
        puts "multi_document_capture_controller document_response: #{document_response.inspect}"

        @url = document_response.dig(:data, :url)

        track_socure_document_request_event(document_request:, document_response:, timer:)
        socure_docv_transaction_token = document_response.dig(
          :data,
          :docvTransactionToken,
        )

        # placeholder until we get an error page for url not being present
        if @url.nil?
          redirect_to idv_socure_document_capture_errors_url(
            error_code: :url_not_found,
            transaction_token: socure_docv_transaction_token,
            multi: true,
          )
          return
        end

        multi_document_capture_session.socure_docv_transaction_token = socure_docv_transaction_token
        multi_document_capture_session.socure_docv_capture_app_url = document_response.dig(
          :data,
          :url,
        )
        multi_document_capture_session.save
      end

      def update
        return if wait_for_result?

        # clear_future_steps!
        idv_session.redo_document_capture = nil # done with this redo
        # Not used in standard flow, here for data consistency with hybrid flow.
        multi_document_capture_session.confirm_ocr

        result = multi_document_capture_session&.load_result
        # TODO: new analytics event?
        analytics.idv_doc_auth_document_capture_submitted(**result.to_h.merge(analytics_arguments))

        Funnel::DocAuth::RegisterStep.new(current_user.id, sp_session[:issuer])
          .call('socure_document_capture', :update, true)
        puts "multi_document_capture_controller update result:\n#{result.inspect}"
        idv_session.multi_document_capture_session_uuid = nil # done with this session
        if result&.success?
          # TODO: update proofing components
          idv_session.multi_evidence_proofed = true
          redirect_to idv_enter_password_url
        else
          redirect_to idv_socure_document_capture_errors_url(
            transaction_token: multi_document_capture_session.socure_docv_transaction_token,
            multi: true,
          )
        end
      end

      def self.step_info
        Idv::StepInfo.new(
          key: :multi_socure_document_capture,
          controller: self,
          action: :new,
          next_steps: [:enter_password],
          preconditions: ->(idv_session:, user:) do
            idv_session.verify_info_step_complete? && !idv_session.verify_by_mail? &&
              idv_session.flow_path == 'standard' &&
              idv_session.multi_document_capture_session_uuid.present? && (
                # mobile
                idv_session.skip_hybrid_handoff ||
                idv_session.desktop_test_mode_enabled?)
          end,
          undo_step: ->(idv_session:, user:) do
            idv_session.vendor_phone_confirmation = nil
            idv_session.address_verification_mechanism = nil
            idv_session.idv_phone_step_document_capture_session_uuid = nil
            idv_session.idv_multi_document_capture_session_uuid = nil
            idv_session.user_phone_confirmation_session = nil
            idv_session.previous_phone_step_params = nil
            idv_session.socure_docv_wait_polling_started_at = nil
          end,
        )
      end

      private

      def wait_for_result?
        multi_document_capture_session.reload unless multi_document_capture_session.result_id
        return false if multi_document_capture_session.load_result.present?

        # If the stored_result is nil, the job fetching the results has not completed.
        analytics.idv_doc_auth_document_capture_polling_wait_visited(**analytics_arguments)

        if multi_document_capture_session.socure_docv_transaction_token.blank?
          redirect_to idv_socure_document_capture_errors_url(
            error_code: :invalid_transaction_token,
            transaction_token: :MISSING_TRANSACTION_TOKEN,
            multi: true,
          )
          return true
        end

        if wait_timed_out?
          analytics.idv_socure_verification_webhook_missing(
            docv_transaction_token: multi_document_capture_session.socure_docv_transaction_token,
          )

          fetch_synchronous_docv_multi_result

          multi_document_capture_session.reload
          return false if multi_document_capture_session.load_result.present?

          redirect_to idv_socure_document_capture_errors_url(
            error_code: :timeout,
            transaction_token: multi_document_capture_session.socure_docv_transaction_token,
            multi: true,
          )
        else
          @refresh_interval =
            IdentityConfig.store.doc_auth_socure_wait_polling_refresh_max_seconds
          render 'idv/socure/document_capture/wait'
        end

        true
      end

      def wait_timed_out?
        if idv_session.socure_docv_wait_polling_started_at.nil?
          idv_session.socure_docv_wait_polling_started_at = Time.zone.now.to_s
          return false
        end
        start = DateTime.parse(idv_session.socure_docv_wait_polling_started_at)
        timeout_period =
          IdentityConfig.store.doc_auth_socure_wait_polling_timeout_minutes.minutes || 2.minutes
        start + timeout_period < Time.zone.now
      end

      def analytics_arguments
        {
          flow_path: flow_path,
          step: 'socure_document_capture',
          analytics_id: 'Doc Auth',
          redo_document_capture: idv_session.redo_document_capture,
          skip_hybrid_handoff: idv_session.skip_hybrid_handoff,
          liveness_checking_required: resolved_authn_context_result.facial_match?,
          selfie_check_required: resolved_authn_context_result.facial_match?,
          pii_like_keypaths: [[:pii]],
        }.merge(ab_test_analytics_buckets)
      end

      def error_redirect_url
        return unless multi_document_capture_session.mdl_requested?

        idv_socure_document_capture_errors_url(
          error_code: :mdl_not_found,
          multi: true,
        )
      end

      def multi_document_capture_session
        return @multi_document_capture_session if defined?(@multi_document_capture_session)

        @multi_document_capture_session = DocumentCaptureSession
          .find_by(uuid: idv_session.multi_document_capture_session_uuid)
      end

      def stored_result
        return @stored_result if defined?(@stored_result)

        @stored_result = multi_document_capture_session&.load_result
      end

      def already_socured?
        return false unless document_capture_session.load_result&.success?

        return true if Rails.env.development?

        document_capture_session.doc_auth_vendor == Idp::Constants::Vendors::SOCURE
      end

      def fetch_synchronous_docv_multi_result
        SocureDocvResultsJob.perform_now(
          document_capture_session_uuid: multi_document_capture_session.uuid,
          async: false,
        )
      end
    end
  end
end
