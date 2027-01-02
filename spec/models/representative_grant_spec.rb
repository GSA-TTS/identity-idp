require 'rails_helper'

RSpec.describe RepresentativeGrant do
  let(:issuer) { register_representative_service.issuer }

  describe '.request!' do
    subject(:grant) do
      described_class.request!(
        representative: create(:user),
        representative_name: 'Dana Cruz',
        issuer:,
        scopes: %w[records:read],
      )
    end

    it 'has a code that is easy to read out, and keeps only a fingerprint of it' do
      expect(grant.code).to match(/\A[A-HJKMNP-Z2-9]{8}\z/)
      expect(described_class.find(grant.id).code).to be_nil
      expect(grant.attributes.to_s).not_to include(grant.code)
    end

    it 'keeps the name as it was verified, and encrypted' do
      expect(described_class.find(grant.id).representative_name).to eq('Dana Cruz')
      expect(grant.encrypted_representative_name).not_to include('Dana')
    end
  end

  describe '.waiting_for' do
    let!(:grant) { create(:representative_grant, issuer:, code: 'ABCD2345') }

    it 'finds a request by its code, however it is typed' do
      expect(described_class.waiting_for('ABCD2345')).to eq(grant)
      expect(described_class.waiting_for(' abcd-2345 ')).to eq(grant)
    end

    it 'finds nothing for another code, or none' do
      expect(described_class.waiting_for('ABCD2346')).to be_nil
      expect(described_class.waiting_for(nil)).to be_nil
    end

    it 'does not find a request that ran out, was ended or is for a service no longer registered' do
      grant.update!(expires_at: 1.minute.ago)
      expect(described_class.waiting_for('ABCD2345')).to be_nil

      grant.update!(expires_at: 1.day.from_now, ended_at: Time.zone.now)
      expect(described_class.waiting_for('ABCD2345')).to be_nil

      grant.update!(ended_at: nil)
      allow(IdentityConfig.store).to receive(:representative_services).and_return({})
      expect(described_class.waiting_for('ABCD2345')).to be_nil
    end
  end

  describe '#approve!' do
    let(:person) { create(:user) }
    let(:grant) { create(:representative_grant, issuer:, scopes: %w[records:read records:file]) }

    def approve(grant)
      grant.approve!(
        person:,
        person_name: 'Jordan Rivera',
        scopes: %w[records:read],
        expires_at: 30.days.from_now,
      )
    end

    it 'lets the representative act, for what the person chose' do
      expect(approve(grant)).to eq(true)
      expect(grant.reload).to have_attributes(
        active?: true, person:, person_name: 'Jordan Rivera', scopes: %w[records:read],
        code_fingerprint: nil
      )
    end

    it 'works once' do
      approve(grant)

      expect(approve(grant)).to eq(false)
    end

    it 'ends what the same two people had at the same service, and nothing else' do
      representative = grant.representative
      replaced = create(:representative_grant, :approved, representative:, person:, issuer:)
      kept = [
        create(:representative_grant, :approved, representative:, person:),
        create(:representative_grant, :approved, representative:, issuer:),
        create(:representative_grant, :approved, person:, issuer:),
      ]
      approve(grant)

      expect(replaced.reload.ended_at).to be_present
      expect(kept.map { it.reload.ended_at }).to all be_nil
    end
  end

  describe '#person_identity' do
    let(:person) { create(:user, :proofed) }
    let(:grant) { create(:representative_grant, :approved, person:, issuer:) }
    let!(:identity) do
      create(
        :service_provider_identity,
        user: person,
        service_provider_record: ServiceProvider.find_by(issuer:),
      )
    end

    it 'is what the service knows the person by' do
      create(:service_provider_identity, user: person)

      expect(grant.person_identity).to eq(identity)
    end

    it 'is nil after the person disconnected from the service' do
      identity.update!(deleted_at: Time.zone.now)

      expect(grant.person_identity).to be_nil
    end

    it 'is nil while the person is suspended' do
      person.update!(suspended_at: Time.zone.now)

      expect(grant.person_identity).to be_nil
    end

    %i[person representative].each do |role|
      it "is nil after the #{role} reset their password" do
        grant.public_send(role).active_profile.deactivate(:password_reset)

        expect(described_class.find(grant.id).person_identity).to be_nil
      end

      it "is nil after the #{role} was rejected for fraud" do
        grant.public_send(role).active_profile.reject_for_fraud(notify_user: false)

        expect(described_class.find(grant.id).person_identity).to be_nil
      end
    end

    it 'is nil when the person is banned from the service' do
      SignInRestriction.create!(user: person, service_provider: issuer)

      expect(grant.person_identity).to be_nil
    end
  end

  describe '#active?' do
    let(:grant) { create(:representative_grant, :approved, issuer:) }

    it 'stops when the grant is ended or runs out' do
      expect(grant.active?).to eq(true)

      travel_to(grant.expires_at + 1.second) { expect(grant.active?).to eq(false) }

      grant.end!
      expect(grant.active?).to eq(false)
    end

    it 'is false for a request that waits' do
      expect(create(:representative_grant, issuer:).active?).to eq(false)
    end
  end
end
