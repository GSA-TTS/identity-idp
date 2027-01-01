require 'rails_helper'

RSpec.describe 'PUT /api/verifier_agents/roster' do
  let(:team_uuid) { 'team-uuid-1' }
  let(:token) { IdentityConfig.store.dashboard_api_token }
  let(:enabled) { true }
  let(:user) { create(:user, :fully_registered) }
  let(:entry) do
    {
      id: 'roster-entry-1',
      name: 'Sample Verifier',
      email: user.email,
      location_id: 'LOC-0042',
      expires_at: 3.months.from_now.iso8601,
      trained_on: 1.month.ago.to_date.iso8601,
    }
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      verifier_agents_enabled: enabled,
      idv_proofing_agent_enabled: true,
      verifier_agents_allowed_teams: [{ 'team_uuid' => team_uuid,
                                        'agency_name' => 'Sample Agency' }],
    )
  end

  def push_roster(body, auth: token)
    put '/api/verifier_agents/roster',
        params: body.to_json,
        headers: { 'Content-Type' => 'application/json', 'X-LOGIN-DASHBOARD-TOKEN' => auth }
  end

  it 'links an entry to the account with that confirmed email' do
    push_roster(
      {
        team_uuid:,
        agency_id: nil,
        agents: [entry, entry.merge(id: 'roster-entry-2', email: 'nobody@example.com')],
      },
    )

    expect(response).to have_http_status(:ok)
    expect(JSON.parse(response.body)).to eq(
      'agents' => [
        { 'id' => 'roster-entry-1', 'linked' => true },
        { 'id' => 'roster-entry-2', 'linked' => false },
      ],
    )
    expect(VerifierAgent.active_for(user)).to have_attributes(location_id: 'LOC-0042')
  end

  it "links an entry by the agency's own ID for the person, and no other" do
    identity = create(:agency_identity, user:, agency: create(:agency), uuid: SecureRandom.uuid)
    link = lambda do |login_uuid, agency_id|
      push_roster({ team_uuid:, agency_id:, agents: [entry.except(:email).merge(login_uuid:)] })
      JSON.parse(response.body)['agents'].sole['linked']
    end

    expect(link.call(identity.uuid, identity.agency_id)).to eq(true)
    expect(link.call(identity.uuid, create(:agency).id)).to eq(false)
    expect(link.call(user.uuid, identity.agency_id)).to eq(false)
  end

  it 'removes entries left out, at once' do
    push_roster({ team_uuid:, agents: [entry] })
    push_roster({ team_uuid:, agents: [] })

    expect(response).to have_http_status(:ok)
    expect(VerifierAgent.active_for(user)).to be_nil
  end

  it 'refuses a team Login.gov has not allowed' do
    push_roster({ team_uuid: 'another-team', agents: [entry] })

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body)['errors']).to include('team_uuid')
  end

  it 'refuses an entry with no expiry, or one more than a year away' do
    push_roster({ team_uuid:, agents: [entry.merge(expires_at: 2.years.from_now.iso8601)] })

    expect(response).to have_http_status(:unprocessable_content)
    expect(JSON.parse(response.body)['errors'])
      .to eq('agents.0' => ['expires_at must be within a year'])
  end

  it 'refuses an entry with no training date, or one in the future' do
    push_roster({ team_uuid:, agents: [entry.except(:trained_on)] })
    expect(JSON.parse(response.body)['errors']).to eq('agents.0' => ['trained_on is required'])

    push_roster({ team_uuid:, agents: [entry.merge(trained_on: 2.days.from_now.to_date.iso8601)] })
    expect(JSON.parse(response.body)['errors'])
      .to eq('agents.0' => ['trained_on must not be in the future'])
  end

  it 'keeps an entry whose training lapsed, but the agent may not verify anyone' do
    push_roster({ team_uuid:, agents: [entry.merge(trained_on: 2.years.ago.to_date.iso8601)] })

    expect(response).to have_http_status(:ok)
    expect(VerifierAgent.active_for(user)).to be_nil
    expect(VerifierAgent.untrained_for(user)).to be_present
  end

  it 'refuses a wrong token' do
    push_roster({ team_uuid:, agents: [entry] }, auth: 'wrong')

    expect(response).to have_http_status(:unauthorized)
  end

  context 'when the feature is off' do
    let(:enabled) { false }

    it 'is not found' do
      push_roster({ team_uuid:, agents: [entry] })

      expect(response).to have_http_status(:not_found)
    end
  end
end
