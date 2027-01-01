require 'rails_helper'

RSpec.describe TwoFactorAuthentication::SignInApprovalPolicy do
  let(:user) { create(:user, sign_in_approval_enabled_at: Time.zone.now) }

  subject(:enabled) { described_class.new(user).enabled? }

  before do
    allow(IdentityConfig.store).to receive(:sign_in_approval_enabled).and_return(true)
    create(:webauthn_configuration, :platform_authenticator, user:)
  end

  it 'is true for someone who turned it on and has a passkey' do
    expect(enabled).to eq(true)
  end

  it 'is false when the feature is off' do
    allow(IdentityConfig.store).to receive(:sign_in_approval_enabled).and_return(false)

    expect(enabled).to eq(false)
  end

  it 'is false for someone who has not turned it on' do
    user.update!(sign_in_approval_enabled_at: nil)

    expect(enabled).to eq(false)
  end

  it 'is false for someone whose only WebAuthn method is a security key' do
    user.webauthn_configurations.update!(platform_authenticator: false)

    expect(enabled).to eq(false)
  end
end
