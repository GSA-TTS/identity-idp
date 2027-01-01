require 'rails_helper'

RSpec.describe ExpireAgencyMessagesJob do
  let(:analytics) { FakeAnalytics.new }

  before { allow(Analytics).to receive(:new).and_return(analytics) }

  it 'deletes what was sealed when a message expires, and the record of it later' do
    waiting = create(:agency_message)
    expired = create(:agency_message, expires_at: 1.minute.ago)
    old = create(
      :agency_message,
      created_at: AgencyMessage::RETENTION.ago - 1.minute,
      expires_at: 23.days.ago,
      envelopes: {},
    )

    described_class.perform_now(Time.zone.now)

    expect(waiting.reload.envelopes).to be_present
    expect(expired.reload.envelopes).to eq({})
    expect(AgencyMessage.exists?(old.id)).to eq(false)
    expect(analytics).to have_logged_event(
      :agency_messages_expired,
      expired_count: 1,
      deleted_count: 1,
    )
  end
end
