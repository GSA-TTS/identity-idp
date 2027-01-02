# frozen_string_literal: true

module Api
  module VerifierAgents
    # The Partner Portal pushes a team's whole verifier roster here after every
    # change, with the same token it uses to push service providers
    # (ServiceProviderController). The answer says which entries matched a
    # Login.gov account, which the Partner Portal shows beside each name.
    class RostersController < ApplicationController
      include RenderConditionConcern

      check_or_render_not_found -> { FeatureManagement.verifier_agents_enabled? }
      prepend_before_action :skip_session_load
      prepend_before_action :skip_session_expiration
      skip_before_action :verify_authenticity_token
      before_action :authorize_dashboard

      def update
        result = ::VerifierAgents::RosterUpdater.new(
          team_uuid: params[:team_uuid],
          agency_id: params[:agency_id].presence&.to_i,
          agents: params[:agents] || [],
        ).call

        analytics.verifier_agent_roster_updated(
          success: result.success?,
          team_uuid: params[:team_uuid].to_s,
          agent_count: result.agents.size,
          linked_count: result.agents.count { |agent| agent[:linked] },
          errors: result.errors.presence,
        )
        if result.success?
          render json: { agents: result.agents }
        else
          render json: { error: 'invalid', errors: result.errors }, status: :unprocessable_content
        end
      rescue ActiveRecord::RecordInvalid
        render json: { error: 'invalid', errors: { agents: ['belong to another team'] } },
               status: :unprocessable_content
      end

      private

      def authorize_dashboard
        token = request.headers['X-LOGIN-DASHBOARD-TOKEN']
        expected = IdentityConfig.store.dashboard_api_token
        return if token.present? && expected.present? &&
                  ActiveSupport::SecurityUtils.secure_compare(token, expected)
        head :unauthorized
      end
    end
  end
end
