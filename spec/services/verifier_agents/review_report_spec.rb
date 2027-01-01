require 'rails_helper'

RSpec.describe VerifierAgents::ReviewReport do
  it 'counts outcomes and signals by agent, most concerning first, with no names' do
    quiet = create(:verifier_agent)
    busy = create(:verifier_agent)
    now = Time.zone.now
    create(:verifier_agent_verification, verifier_agent: quiet, status: 'verified')
    create(
      :verifier_agent_verification,
      verifier_agent: busy, status: 'verified', risk_signals: ['rapid_comparison'],
      evidence_verified_at: now - 2.seconds, attested_at: now
    )
    create(
      :verifier_agent_verification,
      verifier_agent: busy, status: 'failed', failure_reason: 'stopped_for_review',
      risk_signals: ['shared_device'], evidence_verified_at: now - 40.seconds, attested_at: now
    )
    create(:verifier_agent_verification, verifier_agent: busy, created_at: 2.months.ago)

    report = described_class.new(time_range: 30.days.ago..Time.zone.now)

    expect(report.rows.pluck('agent_id')).to eq([busy.dashboard_id, quiet.dashboard_id])
    expect(report.rows.first).to include(
      'started' => 2, 'verified' => 1, 'failed' => 1, 'stopped_for_review' => 1,
      'shared_device' => 1, 'rapid_comparison' => 1, 'median_comparison_seconds' => 21.0
    )
    expect(report.to_csv).to include(busy.dashboard_id)
    expect(report.to_csv).not_to include(busy.name)
  end
end
