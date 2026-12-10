require 'rails_helper'

RSpec.describe ExpirePendingNameUpdatesJob do
  it 'clears the new name from changes older than the expiration window' do
    user = create(:user)
    event = ->(created_at) do
      SecurityEvent.create!(
        user:, event_type: SecurityEvent::NAME_OF_RECORD_CHANGED, issuer: 'urn:example',
        jti: SecureRandom.uuid, occurred_at: created_at, created_at:,
        name_payload: { last_name: 'NEWNAME' }
      )
    end
    expired = event.call(91.days.ago)
    current = event.call(1.day.ago)

    described_class.new.perform(Time.zone.now)

    expect(expired.reload.encrypted_payload).to be_nil
    expect(current.reload.encrypted_payload).to be_present
  end
end
