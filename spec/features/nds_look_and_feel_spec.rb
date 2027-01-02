require 'rails_helper'

RSpec.feature 'NDS look and feel for allowlisted service providers' do
  include SamlAuthHelper
  include OidcAuthHelper

  let(:cookie_jar) { page.driver.browser.rack_mock_session.cookie_jar }
  let(:allowed_issuers) do
    [
      OidcAuthHelper::OIDC_IAL1_ISSUER,
      SamlAuthHelper::SP_ISSUER,
    ]
  end

  before do
    Capybara.reset_sessions!
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return(allowed_issuers)
  end

  scenario 'an allowed OIDC integration uses the NDS layout' do
    visit_idp_from_sp_with_ial1(:oidc)

    expect(page).to have_css('link[href*="nds_application"]', visible: :all)
  end

  scenario 'an allowed SAML integration uses the NDS layout' do
    visit_idp_from_sp_with_ial1(:saml)

    expect(page).to have_css('link[href*="nds_application"]', visible: :all)
  end

  scenario 'a browser arriving through another SP keeps the legacy layout' do
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return([OidcAuthHelper::OIDC_IAL1_ISSUER])

    visit_idp_from_sp_with_ial1(:saml)

    expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
  end

  scenario 'a browser moved to NDS keeps it for another SP until the user opts out' do
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return([OidcAuthHelper::OIDC_IAL1_ISSUER])

    visit_idp_from_sp_with_ial1(:oidc)
    visit_idp_from_sp_with_ial1(:saml)

    expect(page).to have_css('link[href*="nds_application"]', visible: :all)

    click_button t('nds.footer.switch_to_legacy')
    visit_idp_from_sp_with_ial1(:oidc)

    expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
  end

  scenario 'an allowlisted SP does not override a user opt-out' do
    cookie_jar[:nds_layout] = 'opt_out'

    visit_idp_from_sp_with_ial1(:oidc)

    expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
  end

  context 'when NDS is enabled for everyone' do
    let(:allowed_issuers) { [] }
    let(:nds_layout) { have_css('link[href*="nds_application"]', visible: :all) }

    before { set_enabled(true) }

    def set_enabled(enabled)
      allow(IdentityConfig.store).to receive(:nds_look_and_feel_enabled).and_return(enabled)
    end

    scenario 'visits from any SP use the NDS layout' do
      visit_idp_from_sp_with_ial1(:oidc)
      expect(page).to nds_layout

      visit_idp_from_sp_with_ial1(:saml)
      expect(page).to nds_layout
    end

    scenario 'a direct visit uses the NDS layout through sign-in, and its events say so' do
      buckets = []
      allow_any_instance_of(Ahoy::Tracker).to receive(:track) do |_tracker, _name, properties|
        buckets << properties[:ui_refresh_bucket] if properties.key?(:ui_refresh_bucket)
      end
      user = user_with_2fa

      visit root_path
      expect(page).to nds_layout

      fill_in t('account.index.email_short'), with: user.email
      fill_in t('forms.password'), with: user.password
      click_button t('forms.buttons.continue')
      expect(page).to have_current_path(login_two_factor_path(otp_delivery_preference: 'sms'))
      expect(page).to nds_layout
      expect(buckets).to be_present
      expect(buckets).to all(eq('nds'))
    end

    scenario 'a user who switches back to the legacy layout keeps it' do
      visit root_path
      click_button t('nds.footer.switch_to_legacy')
      expect(page).not_to nds_layout

      visit_idp_from_sp_with_ial1(:oidc)
      expect(page).not_to nds_layout
    end

    scenario 'turning it off moves everyone back, and turning it on again keeps opt-outs' do
      cookie_jar[:nds_layout] = 'nds'
      visit root_path
      expect(page).to nds_layout

      set_enabled(false)
      visit root_path
      expect(page).not_to nds_layout
      visit_idp_from_sp_with_ial1(:oidc)
      expect(page).not_to nds_layout

      set_enabled(true)
      cookie_jar[:nds_layout] = 'opt_out'
      visit root_path
      expect(page).not_to nds_layout
    end
  end
end
