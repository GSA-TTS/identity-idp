# frozen_string_literal: true

# What every agent and subject endpoint of the verifier agent API checks first:
# the feature is on, the request is from a signed-in, fully authenticated
# account, and the response carries a CSRF token for the next write.
module VerifierAgentsApiConcern
  extend ActiveSupport::Concern
  include RenderConditionConcern
  include Api::CsrfTokenConcern

  included do
    check_or_render_not_found -> { FeatureManagement.verifier_agents_enabled? }
    prepend_before_action :skip_session_expiration
    before_action :render_unauthorized, unless: :user_fully_authenticated?
    after_action :add_csrf_token_header_to_response
    respond_to :json

    rescue_from ActionController::InvalidAuthenticityToken do
      render json: { error: 'csrf' }, status: :unprocessable_content
    end
  end

  private

  def render_unauthorized
    render json: { error: 'unauthorized' }, status: :unauthorized
  end

  def render_error(error, status)
    render json: { error: }, status:
  end

  def current_agent
    return @current_agent if defined?(@current_agent)
    @current_agent = VerifierAgent.active_for(current_user)
  end

  # Why someone on a roster may not verify anyone right now, or nil. An account
  # on no roster gets no reason.
  def inactive_reason
    if current_agent.nil?
      return VerifierAgent.untrained_for(current_user) ? 'training_expired' : nil
    end
    token = request.headers[VerifierAgents::ManagedDevice::HEADER]
    'device_not_managed' if !VerifierAgents::ManagedDevice.allowed?(agent: current_agent, token:)
  end

  # Analytics properties for a verification. They name the agent by roster
  # entry, the agency's team, the place and the person verified by account
  # UUID, never by name or document.
  def verifier_agent_analytics(verification = nil,
                               agent: verification&.verifier_agent || current_agent)
    {
      verifier_agent: {
        agent_id: agent&.dashboard_id,
        team_uuid: agent&.team_uuid,
        agency_id: agent&.agency_id,
        location_id: verification&.location_id || agent&.location_id,
      },
      verification_id: verification&.uuid,
      subject_user_id: verification&.subject_user&.uuid,
      verification_pathway: VerifierAgentVerification::VERIFICATION_PATHWAY,
      comparison_method: VerifierAgentVerification::COMPARISON_METHOD,
      attendance: VerifierAgentVerification::ATTENDANCE,
    }
  end

  def web_origin
    "#{request.protocol}#{IdentityConfig.store.domain_name}"
  end
end
