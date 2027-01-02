# frozen_string_literal: true

module Idv
  class SsnController < ApplicationController
    include Idv::AvailabilityConcern
    include IdvStepConcern
    include StepIndicatorConcern
    include Steps::ThreatMetrixStepHelper
    include ThreatMetrixConcern

    before_action :confirm_not_rate_limited_after_doc_auth
    before_action :confirm_step_allowed
    before_action :reject_ssn_and_itin_together, only: :update
    before_action :override_csp_for_threat_metrix,
                  if: -> { FeatureManagement.proofing_device_profiling_collecting_enabled? }

    attr_reader :ssn_presenter

    # Keep this code in sync with Idv::InPerson::SsnController

    def show
      @ssn_presenter = build_presenter

      if ssn_presenter.updating_ssn?
        analytics.idv_doc_auth_redo_ssn_submitted(**analytics_arguments)
      end
      analytics.idv_doc_auth_ssn_visited(**analytics_arguments)

      Funnel::DocAuth::RegisterStep.new(current_user.id, sp_session[:issuer])
        .call('ssn', :view, true)

      render 'idv/shared/ssn', locals: threatmetrix_view_variables(ssn_presenter.updating_ssn?)
    end

    def update
      clear_future_steps!

      form_response = submit_national_id
      track_submission(form_response)

      if form_response.success?
        save_national_id
        redirect_to next_url
      else
        flash[:error] = form_response.first_error_message
        render 'idv/shared/ssn', locals: threatmetrix_view_variables(ssn_presenter.updating_ssn?)
      end

      analytics.idv_doc_auth_ssn_submitted(
        **analytics_arguments.merge(form_response.to_h),
      )
    end

    def self.step_info
      Idv::StepInfo.new(
        key: :ssn,
        controller: self,
        next_steps: [:verify_info, :address],
        preconditions: ->(idv_session:, user:) { idv_session.remote_document_capture_complete? },
        undo_step: ->(idv_session:, user:) {
          idv_session.invalidate_ssn_step!
        },
      )
    end

    private

    def reject_ssn_and_itin_together
      doc_auth_params = params[:doc_auth]
      return unless doc_auth_params.respond_to?(:key?)
      return unless doc_auth_params.key?(:ssn) && doc_auth_params.key?(:itin)

      render_bad_request
    end

    def submit_national_id
      if submitting_itin?
        itin_form = stored_itin_form
        form_response = itin_form.submit(itin: submitted_national_id)
        @ssn_presenter = build_presenter(active_tab: :itin, itin_form:)
      else
        ssn_form = Idv::SsnFormatForm.new(idv_session.ssn)
        form_response = ssn_form.submit(ssn: submitted_national_id)
        @ssn_presenter = build_presenter(active_tab: :ssn, ssn_form:)
      end

      form_response
    end

    def build_presenter(active_tab: stored_active_tab, ssn_form: nil, itin_form: nil)
      Idv::SsnPresenter.new(
        sp_name: decorated_sp_session.sp_name,
        ssn_form: ssn_form || stored_ssn_form,
        itin_form: itin_form || stored_itin_form,
        active_tab:,
        step_indicator_steps:,
        itin_enabled: itin_enabled?,
      )
    end

    def stored_itin?
      itin_enabled? && idv_session.itin?
    end

    def stored_active_tab
      stored_itin? ? :itin : :ssn
    end

    def stored_ssn_form
      Idv::SsnFormatForm.new(stored_itin? ? nil : idv_session.ssn)
    end

    def stored_itin_form
      Idv::ItinFormatForm.new(stored_itin? ? idv_session.ssn : nil)
    end

    def submitted_national_id
      submitting_itin? ? ssn_params[:itin] : ssn_params[:ssn]
    end

    def track_submission(form_response)
      attempts_api_tracker.idv_ssn_submitted(
        success: form_response.success?,
        ssn: SsnFormatter.format(submitted_national_id),
        failure_reason: attempts_api_tracker.parse_failure_reason(form_response),
      )

      fraud_ops_tracker.idv_ssn_submitted(
        success: form_response.success?,
        ssn: SsnFormatter.format(submitted_national_id),
        failure_reason: fraud_ops_tracker.parse_failure_reason(form_response),
      )
    end

    def save_national_id
      idv_session.previous_ssn = idv_session.ssn
      idv_session.ssn = SsnFormatter.normalize(submitted_national_id)
      idv_session.national_id_type =
        if submitting_itin?
          Idp::Constants::NationalIdType::ITIN
        else
          Idp::Constants::NationalIdType::SSN
        end
    end

    def submitting_itin?
      itin_enabled? && ssn_params.key?(:itin)
    end

    def next_url
      if idv_session.pii_from_doc.residential_address_required? && !residential_address_entered?
        idv_address_url
      else
        idv_verify_info_url
      end
    end

    # Someone updating their SSN from verify info has already been through the address step.
    # Someone who went back to this page from the address step has not, and still needs it.
    def residential_address_entered?
      ssn_presenter.updating_ssn? && idv_session.updated_user_address.present?
    end

    def analytics_arguments
      {
        flow_path: idv_session.flow_path,
        step: 'ssn',
        analytics_id: 'Doc Auth',
        previous_ssn_edit_distance: previous_ssn_edit_distance,
      }.merge(ab_test_analytics_buckets)
    end

    def ssn_params
      params.require(:doc_auth).permit(:ssn, :itin)
    end

    def itin_enabled?
      ab_test_bucket(:ITIN_ENABLED) == :idv_itin_enabled
    end
  end
end
