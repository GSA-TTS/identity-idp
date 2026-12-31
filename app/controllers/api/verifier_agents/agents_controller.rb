# frozen_string_literal: true

module Api
  module VerifierAgents
    # Whether the signed-in account is an active agent: on a roster the
    # Partner Portal pushed, for a team Login.gov allows, before its expiry.
    class AgentsController < ApplicationController
      include VerifierAgentsApiConcern

      def show
        agent = current_agent
        analytics.verifier_agent_status_requested(
          active: agent.present?,
          **verifier_agent_analytics(agent:),
        )
        return render json: { active: false } if agent.nil?

        render json: {
          active: true,
          agent: {
            id: agent.dashboard_id,
            name: agent.name,
            agency: agent.agency_name,
            location_id: agent.location_id,
            expires_at: agent.expires_at.iso8601,
          },
        }
      end
    end
  end
end
