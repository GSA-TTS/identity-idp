require 'rails_helper'

RSpec.describe NDSEmailPolicy do
  let(:user) { create(:user) }
  let(:issuer) { 'urn:gov:gsa:openidconnect:sp:allowed' }
  let(:other_issuer) { 'urn:gov:gsa:openidconnect:sp:other' }

  subject(:nds?) { described_class.new(user).nds? }

  before do
    create(:service_provider, issuer:)
    create(:service_provider, issuer: other_issuer)
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return([issuer])
  end

  context 'during a request' do
    after { Current.reset }

    it 'matches the NDS UI' do
      Current.nds_layout_check = -> { true }

      expect(nds?).to eq(true)
    end

    it 'matches the legacy UI, even for a user of an allowlisted service provider' do
      create(:service_provider_identity, user:, service_provider: issuer)
      Current.nds_layout_check = -> { false }

      expect(nds?).to eq(false)
    end

    it 'matches the legacy UI of someone who opted out while everyone else gets the NDS UI' do
      allow(IdentityConfig.store).to receive(:nds_look_and_feel_enabled).and_return(true)
      Current.nds_layout_check = -> { false }

      expect(nds?).to eq(false)
    end
  end

  context 'outside of a request' do
    it 'is false for a user who has not come from a service provider' do
      expect(nds?).to eq(false)
    end

    it 'is false for a user of other service providers' do
      create(:service_provider_identity, user:, service_provider: other_issuer)
      create(:profile, user:, initiating_service_provider_issuer: other_issuer)
      create(:in_person_enrollment, user:, issuer: other_issuer)

      expect(nds?).to eq(false)
    end

    it 'is true for a user who has signed in to an allowlisted service provider' do
      create(:service_provider_identity, user:, service_provider: other_issuer)
      create(:service_provider_identity, user:, service_provider: issuer)

      expect(nds?).to eq(true)
    end

    it 'is true for a user who started identity verification from one' do
      create(:profile, user:, initiating_service_provider_issuer: issuer)

      expect(nds?).to eq(true)
    end

    it 'is true for a user with an in-person enrollment from one' do
      create(:in_person_enrollment, user:, issuer:)

      expect(nds?).to eq(true)
    end

    it 'is true for a user who asked to delete their account while signing in to one' do
      DestructiveAccountResetRequest.create!(user:, requesting_issuer: issuer)

      expect(nds?).to eq(true)
    end

    it 'is false when the allowlist is empty' do
      create(:service_provider_identity, user:, service_provider: issuer)
      allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers).and_return([])

      expect(nds?).to eq(false)
    end

    it 'is false without a user' do
      expect(described_class.new.nds?).to eq(false)
    end

    context 'when everyone gets the NDS UI' do
      before do
        allow(IdentityConfig.store).to receive_messages(
          nds_look_and_feel_enabled: true,
          nds_look_and_feel_allowed_sp_issuers: [],
        )
      end

      it 'is true for a user who has not come from a service provider' do
        expect(nds?).to eq(true)
      end

      it 'is true without a user' do
        expect(described_class.new.nds?).to eq(true)
      end
    end
  end
end
