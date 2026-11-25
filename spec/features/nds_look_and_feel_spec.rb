require 'rails_helper'

RSpec.feature 'NDS look and feel experiment' do
  before do
    allow(SecureRandom).to receive(:uuid).and_return('experiment-uuid')

    # The experiment UUID cookie is permanent and short-circuits generation, so a
    # cookie left over from an earlier example in this shard would mask the
    # stubbed UUID. Reset Capybara and clear it from the active RackTest jar.
    Capybara.reset_sessions!
    page.driver.browser.rack_mock_session.cookie_jar.delete('nds_experiment_uuid')
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_percent).and_return(50)
    reload_ab_tests
    stub_const(
      'AbTests::NDS_LOOK_AND_FEEL',
      instance_double(
        AbTest,
        bucket:,
        experiment: 'NDS Look and Feel Phase 1',
        include_in_analytics_event?: true,
      ),
    )
  end

  context 'when the generated experiment UUID is in the NDS bucket' do
    let(:bucket) { :nds }

    scenario 'the first page load uses the NDS layout and stores the UUID' do
      visit root_path

      expect(page).to have_css('link[href*="nds_application"]', visible: :all)
      expect(page.driver.browser.rack_mock_session.cookie_jar[:nds_experiment_uuid])
        .to eq('experiment-uuid')
    end
  end

  context 'when the generated experiment UUID is in the legacy bucket' do
    let(:bucket) { :default }

    scenario 'the first page load uses the legacy layout and stores the UUID' do
      visit root_path

      expect(page).to have_css('.site-wrap.bg-primary-lighter')
      expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
      expect(page.driver.browser.rack_mock_session.cookie_jar[:nds_experiment_uuid])
        .to eq('experiment-uuid')
    end
  end

  context 'when a user in the NDS bucket opts out via the footer' do
    let(:bucket) { :nds }

    scenario 'switches to the legacy layout and persists the opt-out' do
      visit root_path
      expect(page).to have_css('link[href*="nds_application"]', visible: :all)

      click_button t('nds.footer.switch_to_legacy')

      expect(page).to have_current_path(root_path)
      expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
      expect(
        AbTestAssignment.bucket(
          experiment: 'NDS Look and Feel Phase 1',
          discriminator: 'experiment-uuid',
        ),
      ).to eq(:opt_out)

      visit root_path
      expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
    end
  end
end

RSpec.feature 'NDS look and feel for allowlisted service providers' do
  include SamlAuthHelper
  include OidcAuthHelper

  let(:cookie_jar) { page.driver.browser.rack_mock_session.cookie_jar }

  before do
    Capybara.reset_sessions!
    cookie_jar.delete('nds_experiment_uuid')
    # The A/B test itself stays off, so only the allowlist can turn NDS on.
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_percent).and_return(0)
    reload_ab_tests
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return([OidcAuthHelper::OIDC_IAL1_ISSUER])
  end

  scenario 'a browser arriving through an allowlisted SP keeps NDS at another SP' do
    visit_idp_from_sp_with_ial1(:oidc)

    expect(cookie_jar[:sp_issuer]).to eq(OidcAuthHelper::OIDC_IAL1_ISSUER)
    expect(page).to have_css('link[href*="nds_application"]', visible: :all)

    # Start a new session in the same browser, keeping the NDS experiment cookie.
    cookie_jar.delete(APPLICATION_SESSION_COOKIE_KEY)
    visit_idp_from_sp_with_ial1(:saml)

    expect(cookie_jar[:sp_issuer]).to eq(SamlAuthHelper::SP_ISSUER)
    expect(page).to have_css('link[href*="nds_application"]', visible: :all)
  end

  scenario 'a browser arriving through another SP keeps the legacy layout' do
    visit_idp_from_sp_with_ial1(:saml)

    expect(cookie_jar[:sp_issuer]).to eq(SamlAuthHelper::SP_ISSUER)
    expect(page).not_to have_css('link[href*="nds_application"]', visible: :all)
    expect(AbTestAssignment.count).to eq(0)
  end
end
