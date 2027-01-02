require 'rails_helper'

RSpec.describe SecurityEvent do
  describe '#name_update_mismatch' do
    let(:pii) { Pii::Attributes.new(first_name: 'Jane', last_name: 'Smith', dob: '04/01/1990') }
    let(:payload) do
      { first_name: 'jane',
        last_name: 'Doe',
        prior_first_name: 'JANE',
        prior_last_name: 'smith',
        dob: '1990-04-01' }
    end

    def mismatch(**changes)
      described_class.new(name_payload: payload.merge(changes)).name_update_mismatch(pii)
    end

    it 'compares names case-insensitively and accepts legacy date formats' do
      expect(mismatch).to be_nil
    end

    it 'names the reason a change does not belong to the profile' do
      expect(mismatch(prior_last_name: 'Jones')).to eq(:prior_name)
      expect(mismatch(first_name: 'Janet')).to eq(:first_name_changed)
      expect(mismatch(dob: '1991-04-01')).to eq(:dob)
    end
  end

  describe '.pending_name_update_for' do
    let(:user) { create(:user, :proofed) }
    let!(:name_update) do
      described_class.create!(
        user:, event_type: described_class::NAME_OF_RECORD_CHANGED, issuer: 'urn:example',
        jti: SecureRandom.uuid, occurred_at: 1.day.ago, name_payload: { last_name: 'NEWNAME' }
      )
    end

    before do
      allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(true)
      allow(IdentityConfig.store).to receive(:name_update_allowed_issuers)
        .and_return(['urn:example'])
    end

    it 'returns the pending change for a user with an active profile' do
      expect(described_class.pending_name_update_for(user)).to eq(name_update)
    end

    it 'ignores changes from an issuer that is no longer allowed' do
      allow(IdentityConfig.store).to receive(:name_update_allowed_issuers).and_return([])
      expect(described_class.pending_name_update_for(user)).to be_nil
    end

    it 'reports and skips a change that can no longer be decrypted' do
      name_update.update!(encrypted_payload: Base64.strict_encode64('not a ciphertext'))
      expect(NewRelic::Agent).to receive(:notice_error).with(Encryption::EncryptionError)

      expect(described_class.pending_name_update_for(user)).to be_nil
    end

    it 'ignores changes past the expiration window' do
      name_update.update!(created_at: 91.days.ago)
      expect(described_class.pending_name_update_for(user)).to be_nil
    end

    it 'waits while the user has a pending profile' do
      create(:profile, :verify_by_mail_pending, user:)
      expect(described_class.pending_name_update_for(user.reload)).to be_nil
    end

    it 'ignores users without an active profile' do
      user.active_profile.deactivate(:password_reset)
      expect(described_class.pending_name_update_for(user.reload)).to be_nil
    end
  end
end
