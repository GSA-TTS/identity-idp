require 'rails_helper'

RSpec.describe VerifierAgents::RiskSignals do
  let(:subject_user) { create(:user, :fully_registered) }
  let(:verification) do
    create(
      :verifier_agent_verification,
      subject_user:, evidence_verified_at: 1.minute.ago, attested_at: Time.zone.now,
    )
  end
  let(:phone) { '+1 202-555-0199' }
  let(:risk) { described_class.new(verification:, phone:) }

  it 'finds nothing in an ordinary verification' do
    expect(risk.signals).to eq([])
    expect(risk).not_to be_blocking
  end

  it 'finds two accounts used on the same device, and stops it' do
    create(:device, user: verification.agent_user, cookie_uuid: 'same')
    create(:device, user: subject_user, cookie_uuid: 'same')

    expect(risk.signals).to eq(['shared_device'])
    expect(risk).to be_blocking
  end

  it 'does not confuse different devices' do
    create(:device, user: verification.agent_user, cookie_uuid: 'one')
    create(:device, user: subject_user, cookie_uuid: 'two')

    expect(risk.signals).to eq([])
  end

  it 'finds the agent’s own phone number however it is typed, and stops it' do
    create(:phone_configuration, user: verification.agent_user, phone: '+1 202-555-0199')

    expect(described_class.new(verification:, phone: '2025550199').signals).to eq(['shared_phone'])
    expect(risk).to be_blocking
  end

  it 'notes a person flagged before and a comparison made too fast, for review' do
    create(:verifier_agent_verification, subject_user:, fraud_flagged_at: 1.day.ago)
    verification.update!(evidence_verified_at: 2.seconds.ago, attested_at: Time.zone.now)

    expect(risk.signals).to eq(%w[previously_flagged rapid_comparison])
    expect(risk).not_to be_blocking
  end

  it 'stops only for the signals configured' do
    allow(IdentityConfig.store).to receive(:verifier_agents_blocking_signals).and_return([])
    create(:phone_configuration, user: verification.agent_user, phone:)

    expect(risk).not_to be_blocking
  end
end
