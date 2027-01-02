# frozen_string_literal: true

module Api
  module VerifierAgents
    # The agent's side of an in-person verification: start one, show the
    # person a code to consent with on their own phone, read their passport
    # chip or mDL, attest with a fresh passkey that the chip's photo is the
    # person in front of them, then wait while the person adds their Social
    # Security number on their own phone and the proofing agent pipeline runs.
    #
    # Every request checks the roster again, so an agent removed in the
    # Partner Portal is refused at the next step.
    class VerificationsController < ApplicationController
      include VerifierAgentsApiConcern

      CODE_ALPHABET = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'.chars.freeze
      CODE_LENGTH = 8
      EVIDENCE_NONCE_KEY = :verifier_agent_evidence_nonce

      before_action :confirm_agent
      before_action :load_verification, except: :create
      before_action :confirm_open,
                    only: %i[evidence_request evidence attestation_challenge attestation flag]

      def create
        if rate_limiter.limited?
          analytics.verifier_agent_verification_started(
            success: false, error: 'rate_limited',
            **verifier_agent_analytics
          )
          return render_error('rate_limited', :too_many_requests)
        end

        rate_limiter.increment!
        code = nil
        verification = VerifierAgentVerification.transaction do
          VerifierAgentVerification.open.where(agent_user_id: current_user.id).find_each(&:cancel!)
          code, fingerprint = unique_code
          VerifierAgentVerification.create!(
            verifier_agent: current_agent,
            agent_user: current_user,
            agency_id: current_agent.agency_id,
            location_id: current_agent.location_id,
            status: 'awaiting_consent',
            consent_code_fingerprint: fingerprint,
            consent_expires_at: consent_minutes.from_now,
            expires_at: IdentityConfig.store.verifier_agents_session_minutes.minutes.from_now,
          )
        end
        analytics.verifier_agent_verification_started(
          success: true, error: nil,
          **verifier_agent_analytics(verification)
        )

        render json: {
          id: verification.uuid,
          status: verification.status,
          consent: {
            code:,
            url: "#{web_origin}/verify/agent/#{code}",
            expires_at: verification.consent_expires_at.iso8601,
          },
          agency: current_agent.agency_name,
          location_id: verification.location_id,
        }, status: :created
      end

      def show
        render json: verification_body(@verification)
      end

      def destroy
        if @verification.open?
          @verification.cancel!
          analytics.verifier_agent_verification_cancelled(**verifier_agent_analytics(@verification))
        end
        render json: { status: @verification.status }
      end

      def evidence_request
        if @verification.status != 'consented'
          return render_error(
            'not_consented',
            :unprocessable_content,
          )
        end

        nonce = SecureRandom.urlsafe_base64(32)
        # The same value is what the app attests, so the read is tied to this phone and this request
        session[AppAttestationConcern::CHALLENGE_SESSION_KEY] =
          { 'value' => nonce, 'issued_at' => Time.zone.now.to_i }
        session[EVIDENCE_NONCE_KEY] =
          { 'value' => nonce,
            'verification' => @verification.uuid,
            'issued_at' => Time.zone.now.to_i }
        render json: {
          nonce:,
          expires_in: 300,
          passport_chip: true,
          mdl_proximity: IdentityConfig.store.verifier_agents_mdl_proximity_enabled,
          mock_document: FeatureManagement.verifier_agents_mock_evidence_enabled? || nil,
        }.compact
      end

      def evidence
        if @verification.status != 'consented'
          return render_error(
            'not_consented',
            :unprocessable_content,
          )
        end
        issued = session.delete(EVIDENCE_NONCE_KEY)
        return render_error('attestation', :unprocessable_content) if !evidence_attested?
        return render_error('nonce', :unprocessable_content) if !nonce_matches?(issued)

        result = ::VerifierAgents::Evidence.new(params:, nonce: params[:nonce].to_s).call
        analytics.verifier_agent_evidence_submitted(
          success: result.success?,
          error: result.error&.to_s,
          evidence_kind: result.kind&.to_s,
          document_type: result.document&.dig(:type),
          document_issuer: result.document&.dig(:issuer),
          **verifier_agent_analytics(@verification),
        )
        return render_error(result.error.to_s, :unprocessable_content) if !result.success?

        ::VerifierAgents::HeldEvidence.store(@verification, result.pii)
        @verification.update!(
          status: 'evidence_verified',
          document_type: result.document[:type],
          document_issuer: result.document[:issuer],
          document_expires_on: result.document[:expires_on],
          evidence_verified_at: Time.zone.now,
        )
        render json: { status: @verification.status, document: @verification.document_summary }
      end

      def attestation_challenge
        if @verification.status != 'evidence_verified'
          return render_error(
            'evidence_required',
            :unprocessable_content,
          )
        end
        if current_user.webauthn_configurations.none?
          return render_error(
            'passkey_required',
            :unprocessable_content,
          )
        end

        render json: ::VerifierAgents::PasskeyCheck.issue(
          session:, verification: @verification, user: current_user, web_origin:,
        )
      end

      def attestation
        if @verification.status != 'evidence_verified'
          return render_error(
            'evidence_required',
            :unprocessable_content,
          )
        end

        check = ::VerifierAgents::PasskeyCheck.new(
          session:, verification: @verification, user: current_user,
          webauthn: params[:webauthn] || {}, web_origin:
        )
        statement = params[:statement].to_s
        error = if params[:face_matches] != true && params[:face_matches] != 'true'
                  'attestation_required'
                elsif !VerifierAgentVerification::ATTESTATION_STATEMENTS.include?(statement)
                  'attestation_required'
                else
                  check.failure&.to_s
                end

        analytics.verifier_agent_attestation_submitted(
          success: error.nil?,
          error:,
          statement: statement.presence,
          **verifier_agent_analytics(@verification),
        )
        return render_error(error, :unprocessable_content) if error

        @verification.update!(
          status: 'awaiting_subject',
          verification_pathway: VerifierAgentVerification::VERIFICATION_PATHWAY,
          comparison_method: VerifierAgentVerification::COMPARISON_METHOD,
          attendance: VerifierAgentVerification::ATTENDANCE,
          attestation_statement: statement,
          attested_at: Time.zone.now,
          agent_trained_on: current_agent.trained_on,
          attestation_webauthn_configuration_id: check.configuration.id,
        )
        render json: { status: @verification.status }
      end

      # The agent flags the verification as possible fraud. It ends at once and
      # looks to the person like any other cancellation, so an agent facing
      # someone who may be dangerous, or who seems to be pressing someone else,
      # need not say so.
      def flag
        reason = params[:reason].to_s
        if !VerifierAgentVerification::FRAUD_FLAG_REASONS.include?(reason)
          return render_error('invalid_reason', :unprocessable_content)
        end

        @verification.flag_fraud!(reason)
        analytics.verifier_agent_fraud_flagged(reason:, **verifier_agent_analytics(@verification))
        render json: { status: @verification.status }
      end

      private

      # A made-up document, which only works where that is switched on, comes from a browser
      def evidence_attested?
        app_attested? ||
          (params[:mock_document].present? && params[:passport_chip].blank? &&
            params[:mdl_proximity].blank? &&
            FeatureManagement.verifier_agents_mock_evidence_enabled?)
      end

      def confirm_agent
        reason = inactive_reason
        return if current_agent.present? && reason.nil?
        reason ||= 'not_an_agent'
        analytics.verifier_agent_request_refused(
          reason:,
          **verifier_agent_analytics(agent: current_agent),
        )
        render_error(reason, :forbidden)
      end

      def load_verification
        @verification = VerifierAgentVerification.find_by(
          uuid: params[:id].to_s,
          agent_user_id: current_user.id,
          verifier_agent_id: current_agent.id,
        )
        render_error('not_found', :not_found) if @verification.nil?
      end

      def confirm_open
        @verification.current_status
        render_error(@verification.status, :gone) if !@verification.open?
      end

      def nonce_matches?(issued)
        issued.is_a?(Hash) &&
          issued['verification'] == @verification.uuid &&
          issued['issued_at'].to_i >= 5.minutes.ago.to_i &&
          ActiveSupport::SecurityUtils.secure_compare(issued['value'].to_s, params[:nonce].to_s)
      end

      def verification_body(verification)
        status = verification.current_status
        {
          id: verification.uuid,
          status:,
          agency: verification.verifier_agent.agency_name,
          location_id: verification.location_id,
          document: verification.document_summary,
          result: verification.result_summary,
        }.compact
      end

      def unique_code
        5.times do
          code = Array.new(CODE_LENGTH) do
            CODE_ALPHABET[SecureRandom.random_number(CODE_ALPHABET.size)]
          end.join
          fingerprint = VerifierAgentVerification.fingerprint(code)
          if !VerifierAgentVerification.exists?(consent_code_fingerprint: fingerprint)
            return [code,
                    fingerprint]
          end
        end
        raise 'could not make a unique consent code'
      end

      def consent_minutes
        IdentityConfig.store.verifier_agents_consent_minutes.minutes
      end

      def rate_limiter
        @rate_limiter ||= RateLimiter.new(
          user: current_user,
          rate_limit_type: :verifier_agent_verification,
        )
      end
    end
  end
end
