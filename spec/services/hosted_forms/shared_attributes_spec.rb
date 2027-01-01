require 'rails_helper'

RSpec.describe HostedForms::SharedAttributes do
  let(:user) { create(:user, :fully_registered) }
  let(:pii) do
    Pii::Attributes.new(
      first_name: 'Jane', last_name: 'Doe', dob: '12/31/1970', ssn: '900-12-3456',
      address1: '1 Main St', address2: 'Apt 2', city: 'Ogden', state: 'UT',
      zipcode: '84401-1234', phone: '801-555-0142'
    )
  end

  subject(:attributes) { described_class.new(user:, pii:) }

  it 'writes each one as sign-in does' do
    expect(attributes.slice(described_class::ALL)).to eq(
      'email' => user.last_sign_in_email_address.email,
      'given_name' => 'Jane',
      'family_name' => 'Doe',
      'birthdate' => '1970-12-31',
      'address' => {
        formatted: "1 Main St\nApt 2\nOgden, UT 84401",
        street_address: "1 Main St\nApt 2",
        locality: 'Ogden',
        region: 'UT',
        postal_code: '84401',
      },
      'phone' => '+18015550142',
      'social_security_number' => '900-12-3456',
    )
  end

  it 'agrees with the user-information endpoint' do
    identity = create(
      :service_provider_identity,
      user:,
      service_provider: create(:service_provider, :active, :idv).issuer,
      rails_session_id: SecureRandom.uuid,
      ial: 2,
      acr_values: Saml::Idp::Constants::IAL_VERIFIED_ACR,
      scope: 'openid email profile address phone social_security_number',
    )
    create(:profile, :active, :verified, user:)
    OutOfBandSessionAccessor.new(identity.rails_session_id)
      .put_pii(profile_id: user.active_profile.id, pii:, expiration: 60)
    user_info = OpenidConnectUserInfoPresenter.new(identity).user_info.stringify_keys

    described_class::ALL.each do |name|
      expect(attributes.public_send(name)).to eq(user_info[name]), name
    end
  end

  it 'leaves out what was not asked for and what the account does not have' do
    pii.phone = nil
    pii.address1 = ''

    expect(attributes.slice(%w[family_name phone address])).to eq('family_name' => 'Doe')
    expect(described_class.new(user:).slice(['email']).keys).to eq(['email'])
  end
end
