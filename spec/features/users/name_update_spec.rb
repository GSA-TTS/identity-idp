require 'rails_helper'

RSpec.feature 'confirming a name of record change from an agency' do
  include OidcAuthHelper
  include IdvHelper

  let(:user) { create(:user, :proofed) }
  let(:enabled) { true }
  let(:prior_last_name) { 'MCFAKERSON' }

  before do
    allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(enabled)
    SecurityEvent.create!(
      user:,
      event_type: SecurityEvent::NAME_OF_RECORD_CHANGED,
      issuer: 'urn:gov:gsa:openidconnect:sp:ssa',
      jti: SecureRandom.uuid,
      occurred_at: 1.day.ago,
      name_payload: {
        first_name: 'FAKEY',
        middle_name: nil,
        last_name: 'NEWNAME',
        prior_first_name: 'FAKEY',
        prior_last_name:,
        dob: '1938-10-06',
      },
    )
  end

  scenario 'user confirms on the way to an agency, which then gets the new name' do
    verified_at = user.active_profile.verified_at
    client_id = 'urn:gov:gsa:openidconnect:sp:server'
    visit_idp_from_ial2_oidc_sp(client_id:, state: SecureRandom.hex, nonce: SecureRandom.hex)
    sign_in_live_with_2fa(user)

    expect(page).to have_current_path(name_update_path)
    expect(page).to have_content('FAKEY NEWNAME')
    fill_in t('idv.form.password'), with: user.password
    click_button t('users.name_update.confirm')
    acknowledge_and_confirm_personal_key
    click_agree_and_continue_optional

    profile = user.active_profile.reload
    expect(profile.decrypt_pii(user.password).last_name).to eq('NEWNAME')
    expect(profile.verified_at).to eq(verified_at)
    expect(SecurityEvent.pending_name_updates.where(user:)).to be_empty
    expect_delivered_email(
      to: [user.email_addresses.first.email],
      subject: t('user_mailer.verified_name_updated.subject', app_name: APP_NAME),
    )

    code = Rack::Utils.parse_query(URI(oidc_redirect_url).query)['code']
    client_assertion = JWT.encode(
      { iss: client_id,
        sub: client_id,
        aud: api_openid_connect_token_url,
        jti: SecureRandom.hex,
        exp: 5.minutes.from_now.to_i },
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
    expect(JSON.parse(page.body)['family_name']).to eq('NEWNAME')
  end

  context 'when the change does not match the profile' do
    let(:prior_last_name) { 'SOMEONEELSE' }

    scenario 'the change is discarded and the profile is untouched' do
      sign_in_live_with_2fa(user)
      fill_in t('idv.form.password'), with: user.password
      click_button t('users.name_update.confirm')

      expect(page).to have_content(t('users.name_update.mismatch'))
      expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('MCFAKERSON')
      expect(SecurityEvent.pending_name_updates.where(user:)).to be_empty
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
