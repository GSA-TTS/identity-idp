require 'rails_helper'

RSpec.feature 'test accounts' do
  include TestAccountHelper
  include OidcAuthHelper
  include SamlAuthHelper

  let(:client_id) { 'urn:gov:gsa:openidconnect:test' }
  let(:service_provider) { ServiceProvider.find_by(issuer: client_id) }
  let(:allowed_issuers) { [client_id] }
  let(:user) { create(:user, :fully_registered) }
  let(:identity_key) { 'payment_plan' }
  let(:scope) { 'openid email profile address phone social_security_number' }
  let(:acr_values) { Saml::Idp::Constants::IAL_VERIFIED_ACR }
  let(:code_verifier) { SecureRandom.hex }
  let!(:test_account) do
    enable_test_accounts(issuers: allowed_issuers)
    create(:test_account, user:, identity_key:)
  end

  before do
    allow(IdentityConfig.store).to receive(:openid_connect_redirect).and_return('server_side')
    service_provider.update!(redirect_uris: ['http://localhost:7654/auth/result'], ial: 2)
  end

  def visit_service_provider
    visit openid_connect_authorize_path(
      client_id:,
      response_type: 'code',
      acr_values:,
      scope:,
      redirect_uri: 'http://localhost:7654/auth/result',
      state: SecureRandom.hex,
      prompt: 'select_account',
      nonce: SecureRandom.hex,
      code_challenge: Digest::SHA256.urlsafe_base64digest(code_verifier),
      code_challenge_method: 'S256',
    )
  end

  # @return [Array(Hash, Hash)] the verified ID token's claims and the userinfo response
  def redeem_code
    code = Rack::Utils.parse_query(URI(current_url).query)['code']
    page.driver.post(
      api_openid_connect_token_path,
      grant_type: 'authorization_code', code:, code_verifier:,
    )
    tokens = JSON.parse(page.body)
    claims, = JWT.decode(
      tokens['id_token'], AppArtifacts.store.oidc_primary_public_key, true, algorithm: 'RS256'
    )
    page.driver.get(
      api_openid_connect_userinfo_path, {},
      'HTTP_AUTHORIZATION' => "Bearer #{tokens['access_token']}"
    )
    [claims, JSON.parse(page.body)]
  end

  def continue_as_test
    visit_service_provider
    sign_in_live_with_2fa(user)
    expect(page).to have_current_path(test_account_path)
    click_button t('forms.buttons.continue')
    expect(page).to have_current_path(%r{\Ahttp://localhost:7654/auth/result\?code=}, url: true)
  end

  it 'sends the made-up person, marked as a test, without proofing or billing' do
    expect(Idv::Agent).to_not receive(:new)
    visit_service_provider
    sign_in_live_with_2fa(user)

    expect(page).to have_content(
      t('test_accounts.share.alert', sp_name: service_provider.friendly_name),
    )
    expect(page).to have_content('Testy Payer')
    expect(page).to have_content('123-00-4567')

    click_button t('forms.buttons.continue')
    id_token, userinfo = redeem_code

    [id_token, userinfo].each do |claims|
      expect(claims).to include(
        'test_account' => true,
        'test_identity' => { 'id' => 'payment_plan', 'number_type' => 'ssn' },
        'ial' => Saml::Idp::Constants::TEST_ACCOUNT_ACR,
        'given_name' => 'Testy',
        'family_name' => 'Payer',
        'birthdate' => '1980-01-01',
        'social_security_number' => '123-00-4567',
        'phone' => '+18015550100',
      )
      expect(claims['verified_at']).to be_nil
      expect(claims).to_not have_key('identity_resolution')
    end
    expect(id_token['acr']).to eq(Saml::Idp::Constants::TEST_ACCOUNT_ACR)

    expect(SpReturnLog.count).to eq(0)
    expect(SpCost.count).to eq(0)
    expect(user.profiles).to be_empty
    expect(user.identities.last).to have_attributes(
      verified_at: nil, last_ial1_authenticated_at: nil, last_ial2_authenticated_at: nil,
    )
    expect(Db::Identity::SpUserCounts.overall.first['total']).to eq(0)
  end

  it 'asks again for every request' do
    continue_as_test
    visit_service_provider
    expect(page).to have_current_path(test_account_path)
  end

  context 'with an ITIN' do
    let(:identity_key) { 'itin_payment_plan' }

    it 'never sends it as a Social Security number' do
      continue_as_test
      redeem_code.each do |claims|
        expect(claims).to_not have_key('social_security_number')
        expect(claims['test_identity']).to eq(
          'id' => 'itin_payment_plan', 'number_type' => 'itin', 'itin' => '900-00-4567',
        )
      end
    end
  end

  context 'when only some attributes are requested' do
    let(:identity_key) { 'itin_payment_plan' }
    let(:scope) { 'openid email profile:name' }

    it 'shows and sends only those' do
      visit_service_provider
      sign_in_live_with_2fa(user)
      expect(page).to have_content('Testy Payer')
      expect(page).to_not have_content('900-00-4567')
      expect(page).to_not have_content('1 Test Way')

      click_button t('forms.buttons.continue')
      redeem_code.each do |claims|
        expect(claims['given_name']).to eq('Testy')
        expect(claims.to_json).to_not match(/4567|Test Way|birthdate/)
      end
    end
  end

  context 'when only authentication is requested' do
    let(:acr_values) { Saml::Idp::Constants::IAL_AUTH_ONLY_ACR }
    let(:scope) { 'openid email' }

    it 'is still marked as a test, and sends no person' do
      continue_as_test
      redeem_code.each do |claims|
        expect(claims).to include(
          'test_account' => true, 'ial' => Saml::Idp::Constants::TEST_ACCOUNT_ACR,
        )
        expect(claims).to_not have_key('test_identity')
        expect(claims).to_not have_key('given_name')
      end
    end
  end

  context 'when the service provider has not opted in' do
    let(:allowed_issuers) { [] }

    it 'sends nothing' do
      visit_service_provider
      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(
        test_account_refused_path(reason: :service_provider_not_allowed),
      )
      expect(user.identities).to be_empty

      visit test_account_path
      expect(page).to have_current_path(
        test_account_refused_path(reason: :service_provider_not_allowed),
      )
    end
  end

  it 'refuses an account whose enrollment ended or was switched off' do
    test_account.update_columns(expires_at: 1.minute.ago)
    visit_service_provider
    sign_in_live_with_2fa(user)
    expect(page).to have_current_path(test_account_refused_path(reason: :expired))
    expect(page).to have_content(t('test_accounts.refused.ended'))

    allow(IdentityConfig.store).to receive(:test_accounts_enabled).and_return(false)
    visit_service_provider
    expect(page).to have_current_path(test_account_refused_path(reason: :disabled))
  end

  it 'stops sending the person once revoked, even in an open session' do
    continue_as_test
    test_account.update_columns(revoked_at: Time.zone.now)

    redeem_code.each do |claims|
      expect(claims).to include('test_account' => true)
      expect(claims).to_not have_key('test_identity')
      expect(claims.to_json).to_not match(/Testy|4567|Test Way/)
    end
  end

  it 'is refused at a SAML service provider' do
    sign_in_live_with_2fa(user)
    visit_saml_authn_request_url
    expect(page).to have_current_path(
      test_account_refused_path(reason: :protocol_not_supported),
    )
  end

  it 'cannot start identity verification' do
    sign_in_live_with_2fa(user)

    [idv_welcome_path, idv_ssn_path, idv_verify_info_path].each do |path|
      visit path
      expect(page).to have_current_path(
        test_account_refused_path(reason: :identity_verification),
      )
    end
  end

  it 'leaves an ordinary account as it was' do
    visit_service_provider
    sign_in_live_with_2fa(create(:user, :fully_registered))
    expect(page).to have_current_path(idv_welcome_path)

    visit test_account_path
    expect(page).to have_current_path(account_path)
  end
end
