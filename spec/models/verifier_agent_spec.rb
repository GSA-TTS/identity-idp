require 'rails_helper'

RSpec.describe VerifierAgent do
  let(:team_uuid) { 'team-uuid-1' }
  let(:allowed) { [{ 'team_uuid' => team_uuid, 'agency_name' => 'Sample Agency' }] }

  before do
    allow(IdentityConfig.store).to receive(:verifier_agents_allowed_teams).and_return(allowed)
  end

  it 'is active while linked, unexpired and on an allowed team' do
    agent = create(:verifier_agent, team_uuid:)

    expect(agent).to be_active
    expect(agent.agency_name).to eq('Sample Agency')
    expect(described_class.active_for(agent.user)).to eq(agent)
  end

  it 'is not active after its expiry' do
    agent = create(:verifier_agent, team_uuid:)
    agent.update!(expires_at: 1.minute.ago)

    expect(described_class.active_for(agent.user)).to be_nil
  end

  it 'is not active when Login.gov takes its team off the list' do
    agent = create(:verifier_agent, team_uuid:)
    allow(IdentityConfig.store).to receive(:verifier_agents_allowed_teams).and_return([])

    expect(agent).not_to be_active
    expect(described_class.active_for(agent.user)).to be_nil
  end

  it 'is not active until linked to an account' do
    agent = create(:verifier_agent, team_uuid:, user: nil)

    expect(agent).not_to be_active
  end

  it 'is not active once a year has passed since its training' do
    agent = create(:verifier_agent, team_uuid:, trained_on: 365.days.ago.to_date)
    expect(described_class.active_for(agent.user)).to eq(agent)
    expect(described_class.untrained_for(agent.user)).to be_nil

    agent.update!(trained_on: 366.days.ago.to_date)
    expect(agent).not_to be_active
    expect(described_class.active_for(agent.user)).to be_nil
    expect(described_class.untrained_for(agent.user)).to eq(agent)
  end
end
