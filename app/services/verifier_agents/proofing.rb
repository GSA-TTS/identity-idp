# frozen_string_literal: true

module VerifierAgents
  # Hands a verification to the proofing agent pipeline once the person has
  # added their Social Security number, phone and address on their own phone:
  # the same form, job, vendors, emails and binding step an agency's proofing
  # agent uses today (ProofingAgent::ProofUser, ProofingAgentJob), with the
  # document coming from the chip or mDL the agent read in person.
  class Proofing
    Result = Struct.new(:success, :error, :errors, :transaction_id, keyword_init: true) do
      alias_method :success?, :success
    end

    def initialize(verification:, subject:, ssn:, phone:, residential_address:, trace_id: nil)
      @verification = verification
      @subject = subject
      @ssn = ssn.to_s.delete('^0-9')
      @phone = phone.to_s
      @residential_address = residential_address
      @trace_id = trace_id
    end

    def call
      document = HeldEvidence.load(verification)
      return Result.new(success: false, error: :evidence_expired) if document.nil?

      proof_params = build_params(document)
      form = Idv::ProofingAgent::AgentPiiForm.new(pii: proof_params).submit
      if !form.success?
        return Result.new(success: false, error: :invalid, errors: form.errors.keys.map(&:to_s))
      end

      # Asked only once the details are complete, so nobody can learn a signal by trying numbers.
      risk = RiskSignals.new(verification:, phone:)
      verification.update!(risk_signals: risk.signals)
      if risk.blocking?
        verification.stop_for_review!
        HeldEvidence.discard(verification)
        return Result.new(success: true)
      end

      session = DocumentCaptureSession.create!(
        user: subject,
        doc_auth_vendor: Idp::Constants::Vendors::PROOFING_AGENT,
        requested_at: Time.zone.now,
      )
      proofing_rate_limiter.increment!
      ssn_rate_limiter.increment!

      verification.update!(status: 'proofing', document_capture_session: session)
      HeldEvidence.discard(verification)

      ::ProofingAgent::ProofUser.new(proof_params).call(
        proofing_agent_id: agent.dashboard_id,
        proofing_location_id: verification.location_id,
        correlation_id: verification.uuid,
        trace_id:,
        transaction_id: session.uuid,
        final_attempt: true,
        submit_attempts: proofing_rate_limiter.attempts,
        remaining_attempts: proofing_rate_limiter.remaining_count,
      )
      Result.new(success: true, transaction_id: session.uuid)
    end

    def rate_limited?
      proofing_rate_limiter.limited? || ssn_rate_limiter.limited?
    end

    private

    attr_reader :verification, :subject, :ssn, :phone, :residential_address, :trace_id

    def agent
      verification.verifier_agent
    end

    def build_params(document)
      address = residential_address
      address = address.to_unsafe_h if address.respond_to?(:to_unsafe_h)
      address = address.to_h
      address = address.with_indifferent_access.slice(
        :address1, :address2, :city, :state,
        :zip_code
      )
      params = document.merge(
        suspected_fraud: false,
        email: subject_email,
        phone:,
        ssn:,
      )
      if address.values.any?(&:present?)
        params[:residential_address] = address
      elsif params[:state_id].present?
        params[:residential_address] =
          params[:state_id].slice(:address1, :address2, :city, :state, :zip_code)
      end
      params.with_indifferent_access
    end

    def subject_email
      subject.last_sign_in_email_address&.email || subject.confirmed_email_addresses.first&.email
    end

    def proofing_rate_limiter
      @proofing_rate_limiter ||= RateLimiter.new(user: subject, rate_limit_type: :idv_resolution)
    end

    def ssn_rate_limiter
      @ssn_rate_limiter ||= RateLimiter.new(user: subject, rate_limit_type: :proof_ssn)
    end
  end
end
