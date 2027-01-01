require 'rails_helper'
require 'axe-rspec'

RSpec.feature 'Signing in to a service to act for someone' do
  include OidcAuthHelper

  let(:redirect_uri) { 'http://localhost:7654/auth/result' }
  let(:service) do
    register_representative_service(
      friendly_name: 'Benefits', redirect_uris: [redirect_uri], pkce: true,
    )
  end
  let(:representative) { create(:user, :fully_registered) }
  let(:person) { create(:user, :fully_registered) }
  let!(:grant) do
    create(
      :representative_grant,
      :approved,
      representative:,
      person:,
      person_name: 'Jordan Rivera',
      issuer: service.issuer,
      scopes: %w[records:read records:file],
    )
  end
  let(:code_verifier) { SecureRandom.hex }

  before do
    allow(IdentityConfig.store).to receive(:ui_test_bucket_params_enabled).and_return(true)
    create(:service_provider_identity, user: person, service_provider_record: service)
  end

  def visit_service
    visit openid_connect_authorize_path(
      client_id: service.issuer,
      response_type: 'code',
      acr_values: Saml::Idp::Constants::IAL1_AUTHN_CONTEXT_CLASSREF,
      scope: 'openid email acting_for',
      redirect_uri:,
      state: SecureRandom.hex,
      nonce: SecureRandom.hex,
      code_challenge: Digest::SHA256.urlsafe_base64digest(code_verifier),
      code_challenge_method: 'S256',
    )
  end

  def start_sign_in(user)
    visit_service
    sign_in_live_with_2fa(user)
    click_agree_and_continue
  end

  def choose_and_continue(choice)
    choose choice
    click_on t('forms.buttons.continue')
  end

  def access_token
    @access_token ||= begin
      code = UriService.params(oidc_redirect_url)[:code]
      page.driver.post(
        api_openid_connect_token_path, grant_type: 'authorization_code', code:, code_verifier:
      )
      JSON.parse(page.body)['access_token']
    end
  end

  # What the service reads about whoever signed in
  def user_info
    page.driver.get(
      api_openid_connect_userinfo_path, {}, 'HTTP_AUTHORIZATION' => "Bearer #{access_token}"
    )
    JSON.parse(page.body, symbolize_names: true)
  end

  def identifier(user)
    AgencyIdentity.find_by(user:, agency: service.agency).uuid
  end

  scenario 'acting for a person, until they end it' do
    start_sign_in(representative)
    choose_and_continue('Jordan Rivera')

    expect(user_info).to include(
      email: representative.email_addresses.first.email,
      sub: identifier(representative),
      acting_for: {
        sub: identifier(person),
        act: { sub: identifier(representative) },
        scope: 'records:read records:file',
        exp: grant.expires_at.to_i,
      },
    )

    grant.end!

    expect(user_info).to include(sub: identifier(representative))
    expect(user_info).not_to have_key(:acting_for)
  end

  scenario 'signing in for themselves' do
    start_sign_in(representative)
    choose_and_continue(t('acting_for.oneself'))

    expect(user_info).to include(sub: identifier(representative))
    expect(user_info).not_to have_key(:acting_for)
  end

  scenario 'being asked again at the next sign-in' do
    start_sign_in(representative)
    choose_and_continue('Jordan Rivera')
    expect(oidc_redirect_url).to start_with(redirect_uri)

    visit_service
    expect(page).to have_current_path(acting_for_path)
  end

  scenario 'having nobody to act for' do
    start_sign_in(create(:user, :fully_registered))

    expect(user_info).to have_key(:sub)
    expect(user_info).not_to have_key(:acting_for)
  end

  %w[nds legacy].each do |layout|
    scenario "the choice has no accessibility violations (#{layout})", :js do
      start_sign_in(representative)
      visit acting_for_path(ui_test_bucket: layout)

      expect(page).to have_css('h1', text: t('acting_for.heading'))
      expect_page_to_have_no_accessibility_violations(page)
    end
  end
end
