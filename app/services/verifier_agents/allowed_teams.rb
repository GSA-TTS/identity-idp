# frozen_string_literal: true

module VerifierAgents
  # Which Partner Portal teams may have verifier agents at all. The roster
  # itself comes from the Partner Portal, but Login.gov decides which agencies
  # take part, under their agreement, so a team is let in only when it is
  # named in verifier_agents_allowed_teams:
  #
  #   [{ "team_uuid": "…", "agency_name": "Sample Agency" }]
  #
  # Taking a team off the list stops all of its agents at once.
  #
  # A team also lists the SHA-256 digests (hex) of the tokens its device
  # management (MDM) puts in the app's managed configuration, for
  # VerifierAgents::ManagedDevice. More than one lets a token be rotated:
  #
  #   "managed_device_token_digests": ["…"]
  module AllowedTeams
    module_function

    def allowed?(team_uuid)
      entry(team_uuid).present?
    end

    def agency_name(team_uuid)
      entry(team_uuid)&.dig('agency_name')
    end

    def managed_device_token_digests(team_uuid)
      Array(entry(team_uuid)&.dig('managed_device_token_digests')).map(&:to_s)
    end

    def entry(team_uuid)
      return nil if team_uuid.blank?
      Array(IdentityConfig.store.verifier_agents_allowed_teams).find do |team|
        team.is_a?(Hash) && team['team_uuid'].to_s == team_uuid.to_s
      end
    end
  end
end
