require 'rails_helper'

RSpec.describe ExpirePendingNameUpdatesJob do
  let(:now) { Time.zone.now }

  def pending_update(expires_at:)
    PendingNameUpdate.record!(
      user: create(:user),
      issuer: 'urn:gov:gsa:openidconnect:sp:ssa',
      jti: SecureRandom.uuid,
      occurred_at: 1.day.ago,
      payload: { first_name: 'FAKEY', last_name: 'NEWNAME' },
    ).tap { |update| update.update!(expires_at:) }
  end

  it 'deletes expired updates and keeps the rest' do
    expired = pending_update(expires_at: now - 1.minute)
    current = pending_update(expires_at: now + 1.day)

    expect(described_class.new.perform(now)).to eq(1)

    expect(PendingNameUpdate.exists?(expired.id)).to eq(false)
    expect(PendingNameUpdate.exists?(current.id)).to eq(true)
  end

  it 'logs how many it deleted' do
    pending_update(expires_at: now - 1.minute)
    analytics = FakeAnalytics.new
    allow(Analytics).to receive(:new).and_return(analytics)

    described_class.new.perform(now)

    expect(analytics).to have_logged_event(:name_update_expired, count: 1)
  end
end
