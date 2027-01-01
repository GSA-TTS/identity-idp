require 'rails_helper'

RSpec.describe AgencyMessageSender do
  let(:user) { create(:user) }
  let(:signing_key) { new_sealing_key }
  let!(:sender) { register_message_sender(user:, signing_key:) }

  describe '.for_user' do
    subject(:issuers) { described_class.for_user(user).map(&:issuer) }

    it "has the registered system of an agency the person signed in to through the agency's site" do
      expect(issuers).to eq([sender.issuer])
      expect(user.identities.pluck(:service_provider)).not_to include(sender.issuer)
    end

    it 'leaves out an agency the person has never signed in to' do
      other = register_message_sender

      expect(issuers).not_to include(other.issuer)
    end

    it 'leaves out an agency the person disconnected from' do
      user.identities.sole.update!(deleted_at: Time.zone.now)

      expect(issuers).to be_empty
    end

    it 'leaves out a system that is no longer active' do
      sender.update!(active: false)

      expect(issuers).to be_empty
    end

    it 'leaves out a system that is no longer registered' do
      allow(IdentityConfig.store).to receive(:agency_messages_senders).and_return({})

      expect(issuers).to be_empty
    end
  end

  it "has the agency's name and its public key" do
    registered = described_class.for_user(user).sole

    expect(registered.name).to eq(sender.agency.name)
    expect(registered.key).to eq(public_jwk_for(signing_key).stringify_keys)
  end
end
