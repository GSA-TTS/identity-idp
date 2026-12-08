require 'rails_helper'

RSpec.describe PendingNameUpdate do
  let(:user) { create(:user, :proofed) }
  let(:issuer) { 'urn:gov:gsa:openidconnect:sp:ssa' }
  let(:payload) do
    {
      first_name: 'FAKEY',
      middle_name: 'Q',
      last_name: 'NEWNAME',
      prior_first_name: 'FAKEY',
      prior_last_name: 'MCFAKERSON',
      dob: '1938-10-06',
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(true)
  end

  def record!(occurred_at: 1.hour.ago, jti: SecureRandom.uuid, payload: self.payload)
    described_class.record!(user:, issuer:, jti:, occurred_at:, payload:)
  end

  describe '#payload' do
    it 'round-trips the payload through KMS encryption' do
      update = record!

      expect(update.encrypted_payload).not_to include('NEWNAME')
      expect(described_class.find(update.id).payload).to eq(payload)
    end

    it 'keeps only the payload attributes' do
      update = record!(payload: payload.merge(suffix: 'JR', ssn: '900661234'))

      expect(described_class.find(update.id).payload.keys).to match_array(
        described_class::PAYLOAD_ATTRIBUTES,
      )
    end
  end

  describe '.record!' do
    it 'sets the expiration from config' do
      allow(IdentityConfig.store).to receive(:name_update_pending_expiration_days).and_return(30)

      freeze_time do
        expect(record!.expires_at).to eq(30.days.from_now)
      end
    end

    it 'replaces an older update for the same user' do
      record!(occurred_at: 2.days.ago)
      newer = record!(occurred_at: 1.day.ago, payload: payload.merge(last_name: 'NEWER'))

      expect(described_class.where(user:).count).to eq(1)
      expect(described_class.find_by(user:).id).to eq(newer.id)
      expect(described_class.find_by(user:).payload[:last_name]).to eq('NEWER')
    end

    it 'ignores an update older than the one held' do
      record!(occurred_at: 1.day.ago)

      expect(record!(occurred_at: 2.days.ago, payload: payload.merge(last_name: 'OLDER'))).to be_nil
      expect(described_class.find_by(user:).payload[:last_name]).to eq('NEWNAME')
    end
  end

  describe '.actionable_for' do
    it 'returns the unexpired update for a user with an active profile' do
      update = record!

      expect(described_class.actionable_for(user)).to eq(update)
    end

    it 'returns nil when the feature is disabled' do
      record!
      allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(false)

      expect(described_class.actionable_for(user)).to be_nil
    end

    it 'returns nil when the update has expired' do
      record!.update!(expires_at: 1.minute.ago)

      expect(described_class.actionable_for(user)).to be_nil
    end

    it 'returns nil when the user has no active profile' do
      record!
      user.active_profile.deactivate(:password_reset)

      expect(described_class.actionable_for(user.reload)).to be_nil
    end

    it 'returns nil while the user has a pending profile' do
      record!
      create(:profile, :verify_by_mail_pending, user:)

      expect(described_class.actionable_for(user.reload)).to be_nil
    end
  end

  it 'is deleted with the user' do
    record!

    expect { user.destroy! }.to change { described_class.count }.by(-1)
  end
end
