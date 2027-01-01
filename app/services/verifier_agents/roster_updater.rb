# frozen_string_literal: true

module VerifierAgents
  # Replaces one team's roster with the list the Partner Portal pushed. An
  # entry links to a Login.gov account by its UUID, or by an email address the
  # account has confirmed. Entries missing from the list are removed, and any
  # verification they had open is cancelled, so a removal takes effect at once.
  class RosterUpdater
    MAX_AGENTS = 500
    MAX_TERM = (1.year + 1.day).freeze

    Result = Struct.new(:success, :errors, :agents, keyword_init: true) do
      alias_method :success?, :success
    end

    def initialize(team_uuid:, agency_id:, agents:, now: Time.zone.now)
      @team_uuid = team_uuid.to_s
      @agency_id = agency_id
      @agents = agents
      @now = now
    end

    def call
      errors = validation_errors
      return Result.new(success: false, errors:, agents: []) if errors.present?

      linked = []
      VerifierAgent.transaction do
        kept = entries.map { |entry| save_entry(entry).tap { |agent| linked << agent } }
        removed = VerifierAgent.where(team_uuid:).where.not(id: kept.map(&:id))
        cancel_open_verifications(removed)
        removed.find_each do |agent|
          agent.verifications.any? ? agent.update!(user_id: nil, expires_at: now) : agent.destroy!
        end
      end

      Result.new(
        success: true,
        errors: {},
        agents: linked.map { |agent| { id: agent.dashboard_id, linked: agent.user_id.present? } },
      )
    end

    private

    attr_reader :team_uuid, :agency_id, :agents, :now

    def entries
      @entries ||= Array(agents).map do |agent|
        agent.respond_to?(:to_unsafe_h) ? agent.to_unsafe_h : agent.to_h
      end.map(&:with_indifferent_access)
    end

    def validation_errors
      errors = {}
      if !AllowedTeams.allowed?(team_uuid)
        errors[:team_uuid] =
          ['is not allowed to have verifier agents']
      end
      errors[:agents] = ['must be a list'] if !agents.is_a?(Array) && !agents.respond_to?(:each)
      errors[:agents] = ["must have at most #{MAX_AGENTS} entries"] if entries.size > MAX_AGENTS
      entries.each_with_index do |entry, index|
        problems = entry_errors(entry)
        errors[:"agents.#{index}"] = problems if problems.any?
      end
      ids = entries.pluck(:id)
      errors[:agents] = ['ids must be unique'] if ids.uniq.size != ids.size
      errors
    rescue NoMethodError, TypeError
      { agents: ['are malformed'] }
    end

    def entry_errors(entry)
      problems = []
      problems << 'id is required' if entry[:id].blank?
      problems << 'name is required' if entry[:name].blank?
      problems << 'location_id is required' if entry[:location_id].blank?
      if entry[:email].blank? && entry[:login_uuid].blank?
        problems << 'email or login_uuid is required'
      end
      expires_at = parse_time(entry[:expires_at])
      problems << 'expires_at must be in the future' if expires_at.nil? || expires_at <= now
      problems << 'expires_at must be within a year' if expires_at && expires_at > now + MAX_TERM
      # A lapsed date is kept, so the agent can be told; a missing one is refused.
      trained_on = parse_date(entry[:trained_on])
      problems << 'trained_on is required' if trained_on.nil?
      problems << 'trained_on must not be in the future' if trained_on && trained_on > now.to_date
      problems
    end

    def save_entry(entry)
      agent = VerifierAgent.find_or_initialize_by(dashboard_id: entry[:id].to_s)
      raise ActiveRecord::RecordInvalid, agent if agent.persisted? && agent.team_uuid != team_uuid

      agent.assign_attributes(
        team_uuid:,
        agency_id:,
        user_id: account_for(entry)&.id,
        name: entry[:name].to_s.strip,
        location_id: entry[:location_id].to_s.strip,
        expires_at: parse_time(entry[:expires_at]),
        trained_on: parse_date(entry[:trained_on]),
      )
      cancel_open_verifications([agent]) if agent.persisted? && agent.user_id_changed?
      agent.save!
      agent
    end

    def account_for(entry)
      if entry[:login_uuid].present?
        # Agencies know a person by an ID of their own, never by the account's
        AgencyIdentity.find_by(uuid: entry[:login_uuid].to_s, agency_id:)&.user
      else
        address = EmailAddress.find_with_email(entry[:email].to_s)
        address.user if address&.confirmed_at.present?
      end
    end

    def cancel_open_verifications(agents)
      VerifierAgentVerification.open.where(verifier_agent_id: agents.map(&:id)).find_each(&:cancel!)
    end

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end

    def parse_time(value)
      Time.zone.parse(value.to_s)
    rescue ArgumentError
      nil
    end
  end
end
