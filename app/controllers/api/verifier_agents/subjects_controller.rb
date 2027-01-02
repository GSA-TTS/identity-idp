# frozen_string_literal: true

module Api
  module VerifierAgents
    # The side of the person being verified, on their own phone and signed in
    # to their own account: consent to the agent in front of them with the code
    # the agent's phone shows, then add their Social Security number, phone and
    # address. The agent never sees or types them.
    class SubjectsController < ApplicationController
      include VerifierAgentsApiConcern

      def consent_request
        verification = verification_for_code
        return if performed?

        render json: {
          verification_id: verification.uuid,
          agency: verification.verifier_agent.agency_name,
          location_id: verification.location_id,
          agent: { name: verification.verifier_agent.name },
        }
      end

      def consent
        verification = verification_for_code
        return if performed?

        verification.update!(
          status: 'consented',
          subject_user: current_user,
          consented_at: Time.zone.now,
          consent_code_fingerprint: nil,
        )
        analytics.verifier_agent_consent_submitted(
          success: true, error: nil,
          **verifier_agent_analytics(verification)
        )
        render json: { verification_id: verification.uuid, status: verification.status }
      end

      def show
        verification = subject_verification
        return render_error('not_found', :not_found) if verification.nil?

        render json: {
          verification_id: verification.uuid,
          status: verification.current_status,
          agency: verification.verifier_agent.agency_name,
          location_id: verification.location_id,
          document: verification.document_type && { type: verification.document_type },
        }.compact
      end

      def create
        verification = subject_verification
        return render_error('not_found', :not_found) if verification.nil?
        return render_error('agent_inactive', :conflict) if !verification.verifier_agent.active?

        status = verification.current_status
        return render_error('not_ready', :conflict) if status != 'awaiting_subject'

        proofing = ::VerifierAgents::Proofing.new(
          verification:,
          subject: current_user,
          ssn: params[:ssn],
          phone: params[:phone],
          residential_address: params[:residential_address] || {},
          trace_id: amzn_trace_id,
        )
        if proofing.rate_limited?
          analytics.verifier_agent_subject_submitted(
            success: false, error: 'rate_limited',
            **verifier_agent_analytics(verification)
          )
          return render_error('rate_limited', :too_many_requests)
        end

        result = proofing.call
        analytics.verifier_agent_subject_submitted(
          success: result.success? && !verification.stopped_for_review?,
          error: verification.stopped_for_review? ? 'stopped_for_review' : result.error&.to_s,
          risk_signals: verification.risk_signals,
          **verifier_agent_analytics(verification),
        )
        if !result.success?
          return render json: { error: result.error.to_s, fields: result.errors }.compact,
                        status: :unprocessable_content
        end

        # A verification stopped for review reads as one that did not pass, here and to the agent.
        render json: { status: verification.status }, status: :accepted
      end

      private

      def verification_for_code
        if consent_rate_limiter.limited?
          return render_error('rate_limited', :too_many_requests)
        end

        verification = VerifierAgentVerification.for_consent_code(params[:code])
        if verification.nil? || !verification.consent_open? || !verification.verifier_agent.active?
          consent_rate_limiter.increment!
          analytics.verifier_agent_consent_submitted(
            success: false, error: 'not_found',
            **verifier_agent_analytics(agent: nil)
          )
          return render_error('not_found', :not_found)
        end
        if verification.agent_user_id == current_user.id
          analytics.verifier_agent_consent_submitted(
            success: false, error: 'self',
            **verifier_agent_analytics(verification)
          )
          return render_error('self', :unprocessable_content)
        end
        if current_user.identity_verified? || current_user.proofing_agent_user_awaiting_binding?
          analytics.verifier_agent_consent_submitted(
            success: false, error: 'already_verified',
            **verifier_agent_analytics(verification)
          )
          return render_error('already_verified', :conflict)
        end
        verification
      end

      def subject_verification
        VerifierAgentVerification.find_by(
          uuid: params[:verification_id].to_s,
          subject_user_id: current_user.id,
        )
      end

      def consent_rate_limiter
        @consent_rate_limiter ||= RateLimiter.new(
          user: current_user,
          rate_limit_type: :verifier_agent_consent,
        )
      end
    end
  end
end
