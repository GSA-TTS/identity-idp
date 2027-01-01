require 'rails_helper'

RSpec.describe TestAccount do
  include TestAccountHelper

  let(:service_provider) { create(:service_provider) }

  before { enable_test_accounts(issuers: [service_provider.issuer]) }

  describe 'validations' do
    it 'accepts a dedicated account' do
      expect(build(:test_account)).to be_valid
    end

    it 'refuses an account that has been verified, or used with an agency' do
      expect(build(:test_account, user: create(:user, :proofed))).to_not be_valid
      expect(build(:test_account, user: create(:user, :deactivated_password_reset_profile)))
        .to_not be_valid

      user = create(:user)
      create(:service_provider_identity, user:, service_provider: service_provider.issuer)
      expect(build(:test_account, user:)).to_not be_valid
    end

    it 'refuses a second enrollment' do
      test_account = create(:test_account)
      expect(build(:test_account, user: test_account.user)).to_not be_valid
    end

    it 'needs an owner, a reason, and someone else to enroll it' do
      expect(build(:test_account, owner: '')).to_not be_valid
      expect(build(:test_account, reason: '')).to_not be_valid
      expect(build(:test_account, enrolled_by: '')).to_not be_valid
      expect(build(:test_account, owner: 'Same', enrolled_by: 'same')).to_not be_valid
    end

    it 'needs an end date within the limit' do
      expect(build(:test_account, expires_at: nil)).to_not be_valid
      expect(build(:test_account, expires_at: 1.day.ago)).to_not be_valid
      expect(build(:test_account, expires_at: 91.days.from_now)).to_not be_valid
    end

    it 'needs a usable identity' do
      expect(build(:test_account, identity_key: 'missing')).to_not be_valid
    end
  end

  describe '#refusal_reason' do
    let(:test_account) { create(:test_account) }

    subject(:reason) { test_account.refusal_reason(service_provider) }

    it { is_expected.to be_nil }

    it 'refuses a service provider that has not opted in' do
      expect(test_account.refusal_reason(create(:service_provider)))
        .to eq(:service_provider_not_allowed)
      expect(test_account.refusal_reason(nil)).to eq(:service_provider_not_allowed)
    end

    it 'refuses everything when the feature is off' do
      allow(IdentityConfig.store).to receive(:test_accounts_enabled).and_return(false)
      expect(reason).to eq(:disabled)
    end

    it 'refuses a revoked or expired account' do
      test_account.revoked_at = Time.zone.now
      expect(reason).to eq(:revoked)

      test_account.revoked_at = nil
      travel_to(31.days.from_now) do
        expect(test_account.refusal_reason(service_provider)).to eq(:expired)
      end
    end

    it 'refuses when the identity has been taken out of configuration' do
      test_account
      allow(IdentityConfig.store).to receive(:test_accounts_identities).and_return({})
      expect(reason).to eq(:identity_unavailable)
    end
  end

  it 'can never hold a verified profile' do
    test_account = create(:test_account)
    profile = build(:profile, :active, :verified, user: test_account.user)

    expect(profile.save).to eq(false)
    expect(test_account.user.reload.identity_verified?).to eq(false)
  end

  it 'outlives the user it was for' do
    test_account = create(:test_account)
    test_account.user.destroy!

    expect(test_account.reload.owner).to eq('agency.tester')
  end
end
