# frozen_string_literal: true

module Api
  module VerifierAgents
    # Whether the signed-in account is an active agent: on a roster the
    # Partner Portal pushed, for a team Login.gov allows, before its expiry, with
    # training up to date, on a phone the agency manages. Someone who is on a
    # roster but lacks one of the last two is told which.
    class AgentsController < ApplicationController
      include VerifierAgentsApiConcern

      def show
        agent = current_agent
        reason = inactive_reason
        analytics.verifier_agent_status_requested(
          active: agent.present? && reason.nil?,
          reason:,
          **verifier_agent_analytics(agent:),
        )
        if agent.nil? || reason.present?
          return render json: { active: false, reason: }.compact
        end

        render json: {
          active: true,
          agent: {
            id: agent.dashboard_id,
            name: agent.name,
            agency: agent.agency_name,
            location_id: agent.location_id,
            expires_at: agent.expires_at.iso8601,
            trained_until: agent.trained_until.iso8601,
          },
        }
      end
    end
  end
end
