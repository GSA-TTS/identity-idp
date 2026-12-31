# frozen_string_literal: true

module Idv
  # The steps after the document step, as JSON, for a signed-in native app
  # whose document step was a wallet ID or a passport chip read that this
  # server verified itself. The app sends the Social Security number, the
  # address when the ID has none, and asks for the identity resolution check;
  # each answer names the next step. Phone and password are the pages the app
  # already draws from their descriptions, so the answer gives their path.
  #
  # The steps are the ones the website uses. Where those would redirect a
  # browser, the redirect is turned into the name of the step it leads to, so
  # that every rule about which step may follow which stays in one place.
  class DigitalEvidenceController < ApplicationController
    include Idv::AvailabilityConcern
    include IdvStepConcern
    include VerifyInfoConcern
    include DocumentCaptureConcern
    include Steps::ThreatMetrixStepHelper
    include Idv::PassportChipLeaveConcern
    include Idv::DigitalIdLeaveConcern

    # Where a step would send a browser => what the app is told
    STEPS = {
      'idv/ssn#show' => 'ssn',
      'idv/address#new' => 'address',
      'idv/verify_info#show' => 'verify_info',
      'idv/phone#new' => 'phone',
      'idv/otp_verification#show' => 'phone',
      'idv/by_mail/request_letter#index' => 'request_letter',
      'idv/enter_password#new' => 'enter_password',
      'idv/personal_key#show' => 'personal_key',
      'idv#activated' => 'done',
    }.freeze

    # Where a failure would send a browser => the code and status the app is given
    ERRORS = {
      'idv/session_errors#warning' => ['resolution_failed', :unprocessable_content],
      'idv/session_errors#state_id_warning' => ['resolution_failed', :unprocessable_content],
      'idv/session_errors#address_warning' => ['address_unverified', :unprocessable_content],
      'idv/session_errors#exception' => ['vendor_error', :unprocessable_content],
      'idv/session_errors#failure' => ['rate_limited', :too_many_requests],
      'idv/session_errors#ssn_failure' => ['ssn_rate_limited', :too_many_requests],
      'idv/session_errors#rate_limited' => ['rate_limited', :too_many_requests],
      'idv/phone_errors#failure' => ['rate_limited', :too_many_requests],
    }.freeze

    prepend_before_action :confirm_api_ready
    # Outermost, so that a redirect from any check before the action is described too
    prepend_around_action :describe_redirects
    before_action :confirm_not_rate_limited_after_doc_auth
    before_action :confirm_digital_evidence, except: :show

    rescue_from ActionController::InvalidAuthenticityToken do
      answer(error: 'csrf', status: :unprocessable_content)
    end

    # Where the person is: it accepts the verified evidence for the document
    # step when that step is not yet done, and reports on a resolution check
    # that was started.
    def show
      return poll_resolution if idv_session.verify_info_step_document_capture_session_uuid
      return if !accept_digital_evidence
      next_step
    end

    def ssn
      return redirect_to url_for_latest_step if !step_allowed?(Idv::SsnController)
      clear_future_steps_from!(controller: Idv::SsnController)

      form_response = Idv::SsnFormatForm.new(nil).submit(ssn: params[:ssn].to_s)
      track_ssn_submission(form_response)
      analytics.idv_doc_auth_ssn_submitted(
        **ssn_analytics_arguments, **form_response.to_h,
      )
      return answer(error: 'ssn_invalid', status: :unprocessable_content) if !form_response.success?

      idv_session.previous_ssn = idv_session.ssn
      idv_session.ssn = SsnFormatter.normalize(params[:ssn].to_s)
      idv_session.national_id_type = Idp::Constants::NationalIdType::SSN
      generate_threatmetrix_session_id(false)
      next_step
    end

    def address
      return redirect_to url_for_latest_step if !step_allowed?(Idv::AddressController)
      if !idv_session.pii_from_doc.residential_address_required?
        return answer(error: 'address_not_needed', status: :unprocessable_content)
      end
      clear_future_steps_from!(controller: Idv::AddressController)

      form = Idv::AddressForm.new(idv_session.pii_from_doc.to_pii_address)
      form_response = form.submit(params.permit(*Idv::AddressForm::ATTRIBUTES).to_h)
      edited = idv_session.pii_from_doc.to_pii_address != form.updated_user_address
      analytics.idv_address_submitted(
        **form_response.to_h,
        address_edited: edited,
        # The names of the fields that were wrong, not what was in them
        pii_like_keypaths: Idv::AddressForm::ATTRIBUTES.map { |name| [:error_details, name] },
      )
      track_address_submission(form, form_response, edited)
      if !form_response.success?
        return answer(error: 'address_invalid', status: :unprocessable_content)
      end

      idv_session.address_edited = edited
      idv_session.updated_user_address = form.updated_user_address
      next_step
    end

    # Starts the identity resolution check, which includes the check of the
    # Social Security number against the name and date of birth, and answers
    # with its result when it is already done.
    def verify
      return next_step if address_missing?
      return redirect_to url_for_latest_step if !step_allowed?(Idv::VerifyInfoController)
      clear_future_steps_from!(controller: Idv::VerifyInfoController)
      idv_session.invalidate_verify_info_step!
      shared_update
      poll_resolution
    end

    private

    def confirm_api_ready
      if !Idv::DigitalEvidence.enabled?
        answer(error: 'unavailable', status: :service_unavailable)
      elsif !user_fully_authenticated?
        answer(error: 'unauthenticated', status: :unauthorized)
      elsif !capture_session_named?
        answer(error: 'not_found', status: :not_found)
      elsif document_capture_session.cancelled_at
        answer(error: 'cancelled', status: :gone)
      end
    end

    # The capture session the app was given for the document step is the one
    # this person's verification is waiting on, so the evidence on it is theirs.
    def capture_session_named?
      uuid = params[:document_capture_session_uuid].to_s
      uuid.present? && document_capture_session.present? &&
        ActiveSupport::SecurityUtils.secure_compare(uuid, document_capture_session.uuid)
    end

    # Any step may be the app's first call after the wallet or the chip
    def confirm_digital_evidence
      accept_digital_evidence
    end

    # @return [Boolean] Whether the document step is done with digital evidence
    def accept_digital_evidence
      return true if idv_session.digital_evidence_type.present? &&
                     idv_session.remote_document_capture_complete?

      evidence = Idv::DigitalEvidence.type_of(stored_result)
      error = if !document_step_reached?
                'document_step_not_reached'
              elsif evidence.nil?
                'evidence_missing'
              elsif !validation_requirements_met?
                selfie_requirement_met? ? 'evidence_not_accepted' : 'facial_match_required'
              end
      if error
        analytics.idv_digital_evidence_refused(error:, evidence:)
        answer(error:, status: :conflict)
        return false
      end

      clear_future_steps_from!(controller: Idv::LinkSentController)
      extract_pii_from_doc(current_user)
      analytics.idv_digital_evidence_accepted(evidence:)
      idv_session.flow_path ||= 'hybrid'
      idv_session.redo_document_capture = nil
      finish_passport_chip_hand_off
      finish_digital_id_hand_off
      true
    end

    # The person agreed to verify and was given this capture session for the
    # document step; the evidence is only taken at that step.
    def document_step_reached?
      idv_session.idv_consent_given? && (
        step_allowed?(Idv::LinkSentController) || step_allowed?(Idv::DocumentCaptureController)
      )
    end

    def address_missing?
      idv_session.pii_from_doc&.residential_address_required? &&
        idv_session.updated_user_address.blank?
    end

    def next_step
      if !idv_session.ssn_step_complete?
        redirect_to idv_ssn_url
      elsif address_missing?
        redirect_to idv_address_url
      elsif !idv_session.verify_info_step_complete?
        redirect_to idv_verify_info_url
      else
        redirect_to url_for_latest_step
      end
    end

    def poll_resolution
      state = load_async_state
      if state.done?
        async_state_done(state)
      elsif state.in_progress?
        answer(step: 'verify_info', resolution: 'pending')
      else
        analytics.idv_proofing_resolution_result_missing if state.missing?
        delete_async
        answer(step: 'verify_info', resolution: 'ready', error: 'timeout')
      end
    end

    def step_allowed?(controller)
      flow_policy.controller_allowed?(controller:)
    end

    # The shared steps redirect as they do for a browser. The app is told the
    # step instead, with the path of the page that describes it.
    def describe_redirects
      yield
      return if !response.redirect?
      location = response.location
      response.headers.delete('Location')
      route = recognized(location)
      key = route && "#{route[:controller]}##{route[:action]}"

      if (error, status = ERRORS[key])
        remaining = resolution_rate_limiter.remaining_count if error == 'resolution_failed'
        describe(error:, path: URI.parse(location).path, status:, remaining_attempts: remaining)
      elsif (step = STEPS[key])
        describe(step:, path: URI.parse(location).path, status: :ok)
      elsif route
        describe(step: 'page', path: URI.parse(location).path, status: :ok)
      else
        describe(step: 'page', url: location, status: :ok)
      end
    end

    def recognized(location)
      uri = URI.parse(location)
      return if uri.host.present? && uri.host != request.host
      Rails.application.routes.recognize_path(uri.path, method: :get)
    rescue URI::InvalidURIError, ActionController::RoutingError
      nil
    end

    def describe(status:, **fields)
      body = body_for(**fields)
      analytics.idv_digital_evidence_step_answered(
        action: action_name, step: body[:step], resolution: body[:resolution], error: body[:error],
      )
      response.status = Rack::Utils.status_code(status)
      response.content_type = 'application/json'
      response.body = body.to_json
    end

    def answer(status: :ok, **fields)
      body = body_for(**fields)
      analytics.idv_digital_evidence_step_answered(
        action: action_name, step: body[:step], resolution: body[:resolution], error: body[:error],
      )
      render json: body, status:
    end

    def body_for(step: nil, resolution: nil, **fields)
      resolution ||= verify_info_resolution if step == 'verify_info'
      {
        step:,
        resolution:,
        evidence: idv_session_ready? ? idv_session.digital_evidence_type : nil,
        device_profiling: step == 'verify_info' ? device_profiling : nil,
        **fields,
      }.compact
    end

    def idv_session_ready?
      user_fully_authenticated?
    end

    def verify_info_resolution
      idv_session.verify_info_step_document_capture_session_uuid ? 'pending' : 'ready'
    end

    # A browser runs the device profiling script on the page that asks for
    # the Social Security number. An app given this session can run the
    # vendor's mobile profiling with it before asking for the check.
    def device_profiling
      return if !FeatureManagement.proofing_device_profiling_collecting_enabled?
      session_id = idv_session.threatmetrix_session_id
      { session_id: } if session_id
    end

    def track_ssn_submission(form_response)
      formatted = SsnFormatter.format(params[:ssn].to_s)
      [attempts_api_tracker, fraud_ops_tracker].each do |tracker|
        tracker.idv_ssn_submitted(
          success: form_response.success?,
          ssn: formatted,
          failure_reason: tracker.parse_failure_reason(form_response),
        )
      end
    end

    def track_address_submission(form, form_response, edited)
      [attempts_api_tracker, fraud_ops_tracker].each do |tracker|
        tracker.idv_address_submitted(
          success: form_response.success?,
          address1: form.address1,
          address2: form.address2,
          address_edited: edited,
          city: form.city,
          state: form.state,
          zip: form.zipcode,
          country: 'US',
          failure_reason: tracker.parse_failure_reason(form_response),
        )
      end
    end

    def ssn_analytics_arguments
      {
        flow_path: idv_session.flow_path,
        step: 'ssn',
        analytics_id: 'Doc Auth',
        previous_ssn_edit_distance:,
      }.merge(ab_test_analytics_buckets)
    end

    # Used by VerifyInfoConcern
    def analytics_arguments
      {
        flow_path:,
        step: 'verify',
        analytics_id: 'Doc Auth',
        idv_stepdown: request_has_stepped_down?,
      }.merge(ab_test_analytics_buckets)
    end

    def flow_param; end

    # Used by VerifyInfoConcern, as Idv::VerifyInfoController builds it
    def pii
      idv_session.pii_from_doc.to_h.merge(
        ssn: idv_session.ssn,
        consent_given_at: idv_session.idv_consent_given_at,
        aamva_verified_attributes: idv_session.aamva_verified_attributes,
        address_edited: !!idv_session.address_edited,
        **idv_session.updated_user_address.to_h,
      ).with_indifferent_access
    end
  end
end
