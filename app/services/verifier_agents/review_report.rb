# frozen_string_literal: true

require 'csv'

module VerifierAgents
  # One line per agent and location for a period, for the person who reviews
  # verifications for collusion: how many ended how, how many carry each risk
  # signal, and how long the agent usually took to compare. Agents are named by
  # roster entry and people not at all.
  class ReviewReport
    OUTCOMES = %w[verified failed cancelled expired].freeze
    HEADERS = [
      'agent_id', 'team_uuid', 'location_id', 'trained_on', 'started', *OUTCOMES, 'flagged',
      'stopped_for_review', *RiskSignals::ALL, 'median_comparison_seconds'
    ].freeze

    def initialize(time_range:)
      @time_range = time_range
    end

    # The agents with the most signals and flags come first.
    def rows
      grouped.map { |(agent, location_id), list| row(agent, location_id, list) }
        .sort_by { |row| [-concerns(row), row['agent_id']] }
    end

    def to_csv
      CSV.generate do |csv|
        csv << HEADERS
        rows.each { |row| csv << row.values_at(*HEADERS) }
      end
    end

    private

    attr_reader :time_range

    def grouped
      VerifierAgentVerification
        .where(created_at: time_range)
        .includes(:verifier_agent)
        .group_by { |verification| [verification.verifier_agent, verification.location_id] }
    end

    def row(agent, location_id, list)
      {
        'agent_id' => agent.dashboard_id,
        'team_uuid' => agent.team_uuid,
        'location_id' => location_id,
        'trained_on' => agent.trained_on.iso8601,
        'started' => list.size,
        **OUTCOMES.index_with { |status| list.count { |v| v.status == status } },
        'flagged' => list.count(&:fraud_flagged_at),
        'stopped_for_review' => list.count(&:stopped_for_review?),
        **RiskSignals::ALL.index_with { |name| list.count { |v| v.risk_signals.include?(name) } },
        'median_comparison_seconds' => median(list.filter_map { |v| comparison_seconds(v) }),
      }
    end

    def concerns(row)
      row.values_at('flagged', *RiskSignals::ALL).sum
    end

    def comparison_seconds(verification)
      return if verification.attested_at.nil? || verification.evidence_verified_at.nil?
      (verification.attested_at - verification.evidence_verified_at).round
    end

    def median(values)
      return if values.empty?
      sorted = values.sort
      middle = sorted.size / 2
      sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
    end
  end
end
