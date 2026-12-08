require 'rails_helper'

RSpec.feature 'confirming a name of record change from an agency' do
  include OidcAuthHelper
  include IdvHelper

  let(:user) { create(:user, :proofed) }
  let(:agency_issuer) { 'urn:gov:gsa:openidconnect:sp:ssa' }
  let(:payload) do
    {
      first_name: 'FAKEY',
      middle_name: nil,
      last_name: 'NEWNAME',
      prior_first_name: 'FAKEY',
      prior_last_name: 'MCFAKERSON',
      dob: '1938-10-06',
    }
  end
  let(:enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(enabled)
    PendingNameUpdate.record!(
      user:,
      issuer: agency_issuer,
      jti: SecureRandom.uuid,
      occurred_at: 1.day.ago,
      payload:,
    )
  end

  scenario 'user confirms the change, gets a new personal key, and sees the new name' do
    sign_in_live_with_2fa(user)

    expect(page).to have_current_path(name_update_path)
    expect(page).to have_content(t('users.name_update.heading'))
    expect(page).to have_content('FAKEY NEWNAME')

    fill_in t('idv.form.password'), with: user.password
    click_button t('users.name_update.confirm')

    expect(page).to have_current_path(manage_personal_key_path)
    acknowledge_and_confirm_personal_key

    expect(page).to have_current_path(account_path)
    expect(page).to have_content('NEWNAME')
    expect(PendingNameUpdate.where(user:)).to be_empty
    expect_delivered_email(
      to: [user.email_addresses.first.email],
      subject: t('user_mailer.verified_name_updated.subject', app_name: APP_NAME),
    )
  end

  scenario 'the service provider gets the new name in the same session' do
    client_id = 'urn:gov:gsa:openidconnect:sp:server'
    visit_idp_from_ial2_oidc_sp(client_id:, state: SecureRandom.hex, nonce: SecureRandom.hex)
    sign_in_live_with_2fa(user)

    expect(page).to have_current_path(name_update_path)
    fill_in t('idv.form.password'), with: user.password
    click_button t('users.name_update.confirm')
    acknowledge_and_confirm_personal_key
    click_agree_and_continue_optional

    code = Rack::Utils.parse_query(URI(oidc_redirect_url).query)['code']
    expect(code).to be_present

    client_assertion = JWT.encode(
      {
        iss: client_id,
        sub: client_id,
        aud: api_openid_connect_token_url,
        jti: SecureRandom.hex,
        exp: 5.minutes.from_now.to_i,
      },
      OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp.key').read),
      'RS256',
    )
    page.driver.post(
      api_openid_connect_token_path,
      grant_type: 'authorization_code',
      code:,
      client_assertion_type: 'urn:ietf:params:oauth:client-assertion-type:jwt-bearer',
      client_assertion:,
    )
    access_token = JSON.parse(page.body)['access_token']

    page.driver.get(
      api_openid_connect_userinfo_path, {},
      'HTTP_AUTHORIZATION' => "Bearer #{access_token}"
    )
    userinfo = JSON.parse(page.body)
    expect(userinfo['given_name']).to eq('FAKEY')
    expect(userinfo['family_name']).to eq('NEWNAME')
  end

  scenario 'user enters the wrong password' do
    sign_in_live_with_2fa(user)

    fill_in t('idv.form.password'), with: 'not the password'
    click_button t('users.name_update.confirm')

    expect(page).to have_content(t('errors.messages.password_incorrect'))
    expect(PendingNameUpdate.where(user:)).to be_present
  end

  scenario 'user skips the change until the next sign-in' do
    sign_in_live_with_2fa(user)
    click_button t('users.name_update.skip')

    expect(page).to have_current_path(account_path)
    expect(page).to have_content('MCFAKERSON')

    visit account_path
    expect(page).to have_current_path(account_path)
    expect(PendingNameUpdate.where(user:)).to be_present
  end

  scenario 'user declines the change' do
    sign_in_live_with_2fa(user)
    click_button t('users.name_update.decline')

    expect(page).to have_current_path(account_path)
    expect(page).to have_content('MCFAKERSON')
    expect(PendingNameUpdate.where(user:)).to be_empty
  end

  context 'when the change does not match the profile' do
    let(:payload) { super().merge(prior_last_name: 'SOMEONEELSE') }

    scenario 'the change is discarded and the user is told' do
      sign_in_live_with_2fa(user)
      fill_in t('idv.form.password'), with: user.password
      click_button t('users.name_update.confirm')

      expect(page).to have_current_path(account_path)
      expect(page).to have_content(t('users.name_update.mismatch'))
      expect(page).to have_content('MCFAKERSON')
      expect(PendingNameUpdate.where(user:)).to be_empty
    end
  end

  context 'when the feature is disabled' do
    let(:enabled) { false }

    scenario 'the user is not asked and the page is unavailable' do
      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(account_path)

      visit name_update_path
      expect(page).to have_current_path(account_path)
    end
  end
end
