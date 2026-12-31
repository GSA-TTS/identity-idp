require 'rails_helper'

RSpec.feature 'NDS look and feel for direct visits to Login.gov' do
  include SamlAuthHelper
  include OidcAuthHelper

  let(:cookie_jar) { page.driver.browser.rack_mock_session.cookie_jar }
  let(:allowed_issuers) { [] }
  let(:nds_layout) { have_css('link[href*="nds_application"]', visible: :all) }

  before do
    Capybara.reset_sessions!
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return(allowed_issuers)
    set_percent(100)
  end

  after { reload_ab_tests_with_real_config }

  def set_percent(percent)
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_direct_visit_percent)
      .and_return(percent)
    reload_ab_tests
  end

  scenario 'the sign-in page and the pages after it use the NDS layout' do
    user = user_with_2fa

    visit root_path

    expect(page).to nds_layout

    fill_in t('account.index.email_short'), with: user.email
    fill_in t('forms.password'), with: user.password
    click_button t('forms.buttons.continue')

    expect(page).to have_current_path(login_two_factor_path(otp_delivery_preference: 'sms'))
    expect(page).to nds_layout
  end

  scenario 'the create account page uses the NDS layout' do
    visit sign_up_email_path

    expect(page).to nds_layout
  end

  scenario 'someone who is not picked keeps the legacy layout and does not get a cookie for it' do
    set_percent(50)
    cookie_jar[:browser_id] = 'browser-5' # This ID is not in the first 50 percent

    visit root_path

    expect(page).not_to nds_layout
    expect(cookie_jar[:nds_layout]).to be_blank
  end

  scenario 'nothing changes at 0 percent' do
    set_percent(0)

    visit root_path

    expect(page).not_to nds_layout
    expect(cookie_jar[:nds_layout]).to be_blank
    expect(cookie_jar[:browser_id]).to be_blank
  end

  scenario 'changing the percentage moves people back to the legacy layout and to NDS again' do
    visit root_path
    expect(page).to nds_layout

    set_percent(0)
    visit root_path
    expect(page).not_to nds_layout

    set_percent(100)
    visit root_path
    expect(page).to nds_layout
  end

  scenario 'a user who switched back to the legacy layout keeps it' do
    visit root_path
    click_button t('nds.footer.switch_to_legacy')
    visit root_path

    expect(page).not_to nds_layout
  end

  scenario 'someone who comes from another SP keeps the legacy layout' do
    visit_idp_from_sp_with_ial1(:oidc)

    expect(page).not_to nds_layout
  end

  scenario 'an invalid request from another SP does not count as a direct visit' do
    visit openid_connect_authorize_path(ial1_params.merge(redirect_uri: 'https://not-registered.example.com'))

    expect(page).to have_content(t('openid_connect.authorization.errors.redirect_uri_no_match'))
    expect(page).not_to nds_layout
    expect(cookie_jar[:nds_layout]).to be_blank
  end

  scenario 'signing out from another SP does not count as a direct visit' do
    user = user_with_2fa
    visit_idp_from_sp_with_ial1(:oidc)
    fill_in_credentials_and_submit(user.email, user.password)
    fill_in_code_with_last_phone_otp
    click_submit_default

    visit openid_connect_logout_path(
      client_id: OidcAuthHelper::OIDC_IAL1_ISSUER,
      post_logout_redirect_uri: 'http://localhost:7654/auth/result',
      state: SecureRandom.hex,
    )

    expect(page).to have_content(t('openid_connect.logout.confirm', app_name: APP_NAME))
    expect(page).not_to nds_layout
    expect(cookie_jar[:nds_layout]).to be_blank
  end

  context 'with an allowlisted SP' do
    let(:allowed_issuers) { [OidcAuthHelper::OIDC_IAL1_ISSUER] }

    scenario 'someone who comes from the SP gets the NDS layout at any percentage' do
      set_percent(0)

      visit_idp_from_sp_with_ial1(:oidc)

      expect(page).to nds_layout
    end

    scenario 'someone who first visited directly keeps NDS from the SP when the percentage is 0' do
      visit root_path
      visit_idp_from_sp_with_ial1(:oidc)
      set_percent(0)
      visit root_path

      expect(page).to nds_layout
    end
  end
end
