require 'rails_helper'

RSpec.describe AgencyMessage do
  describe '#state' do
    it 'is sent while a phone can still fetch it' do
      expect(build(:agency_message).state).to eq('sent')
    end

    it 'is undelivered when the person had no phone for it' do
      expect(build(:agency_message, envelopes: {}).state).to eq('undelivered')
    end

    it 'is undelivered when no phone fetched it in time' do
      expect(build(:agency_message, expires_at: 1.minute.ago).state).to eq('undelivered')
    end

    it 'stays delivered once a phone fetched it' do
      message = build(
        :agency_message, delivered_at: 1.day.ago, expires_at: 1.minute.ago, envelopes: {}
      )

      expect(message.state).to eq('delivered')
    end
  end
end
