require 'rails_helper'

RSpec.feature 'confirming a name of record change from an agency' do
  include OidcAuthHelper
  include IdvHelper
  include PersonalKeyHelper

  let(:user) { create(:user, :proofed) }
  let(:enabled) { true }
  let(:prior_last_name) { 'MCFAKERSON' }
  let(:dob) { '1938-10-06' }

  before do
    allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(enabled)
    allow(IdentityConfig.store).to receive(:name_update_allowed_issuers)
      .and_return(['urn:gov:gsa:openidconnect:sp:ssa'])
    hold_name_update('NEWNAME', occurred_at: 1.day.ago)
  end

  def hold_name_update(last_name, occurred_at:)
    SecurityEvent.create!(
      user:,
      event_type: SecurityEvent::NAME_OF_RECORD_CHANGED,
      issuer: 'urn:gov:gsa:openidconnect:sp:ssa',
      jti: SecureRandom.uuid,
      occurred_at:,
      name_payload: {
        first_name: 'FAKEY',
        middle_name: nil,
        last_name:,
        prior_first_name: 'FAKEY',
        prior_last_name:,
        dob:,
      },
    )
  end

  def saved_copies
    user.active_profile.reload
      .slice(:encrypted_pii_multi_region, :encrypted_pii_recovery_multi_region)
  end

  scenario 'the update is applied at sign-in and the agency gets the new name' do
    verified_at = user.active_profile.verified_at
    copies = saved_copies
    client_id = 'urn:gov:gsa:openidconnect:sp:server'
    visit_idp_from_ial2_oidc_sp(client_id:, state: SecureRandom.hex, nonce: SecureRandom.hex)

    sign_in_user(user)
    expect(saved_copies).to eq(copies) # password entered, MFA not yet: nothing changed

    uncheck(t('forms.messages.remember_device'))
    fill_in_code_with_last_phone_otp
    click_submit_default
    expect(page).to have_current_path(manage_personal_key_path)
    expect(page).to have_content(t('users.name_update.updated', name: 'FAKEY NEWNAME'))
    expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('NEWNAME')
    personal_key = scrape_personal_key
    acknowledge_and_confirm_personal_key
    click_agree_and_continue_optional

    profile = user.active_profile.reload
    recovered = profile.recover_pii(PersonalKeyGenerator.new(user).normalize(personal_key))
    expect(recovered.last_name).to eq('NEWNAME')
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

  scenario 'saved verification history is re-encrypted with the new personal key' do
    allow(IdentityConfig.store).to receive(:historical_attempts_api_enabled).and_return(true)
    attempt_events = [{ 'event' => 'example' }]
    user.active_profile.create_user_proofing_event(
      password: user.password,
      personal_key: PersonalKeyGenerator.new(user).generate!,
      attempt_events:,
    )

    sign_in_live_with_2fa(user)
    personal_key = scrape_personal_key

    recovered = user.active_profile.reload.recover_attempt_events(personal_key:)
    expect(JSON.parse(recovered)).to eq(attempt_events)
  end

  context 'when the user stops before MFA' do
    let!(:copies) { saved_copies }

    before do
      sign_in_user(user)
      Capybara.reset_session!
    end

    scenario 'nothing changes, and the next sign-in applies the update' do
      expect(saved_copies).to eq(copies)

      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(manage_personal_key_path)
      personal_key = PersonalKeyGenerator.new(user).normalize(scrape_personal_key)
      profile = user.active_profile.reload
      expect(profile.decrypt_pii(user.password).last_name).to eq('NEWNAME')
      expect(profile.recover_pii(personal_key).last_name).to eq('NEWNAME')
      expect(SecurityEvent.pending_name_updates.where(user:)).to be_empty
    end

    scenario 'the next change from the agency still applies' do
      # As SecurityEventForm holds it: from the name that the profile has
      SecurityEvent.pending_name_updates.find_by(user:).update!(encrypted_payload: nil)
      hold_name_update('SECONDNAME', occurred_at: 1.hour.ago)

      sign_in_live_with_2fa(user)

      expect(page).to have_content(t('users.name_update.updated', name: 'FAKEY SECONDNAME'))
      expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('SECONDNAME')
    end

    scenario 'a change that expires leaves the profile as it was' do
      travel_to((IdentityConfig.store.name_update_pending_expiration_days + 1).days.from_now) do
        sign_in_live_with_2fa(user)

        expect(page).to have_no_current_path(manage_personal_key_path)
        expect(saved_copies).to eq(copies)
      end
    end
  end

  scenario 'a profile that changes before MFA is not overwritten with the prepared copy' do
    sign_in_user(user)
    profile = user.active_profile.reload
    pii = profile.decrypt_pii(user.password)
    pii.zipcode = '20405'
    profile.encrypt_pii(pii, user.password)
    profile.save!

    uncheck(t('forms.messages.remember_device'))
    fill_in_code_with_last_phone_otp
    click_submit_default

    expect(page).to have_current_path(capture_password_path)
    fill_in t('account.index.password'), with: user.password
    click_submit_default

    expect(page).to have_current_path(manage_personal_key_path)
    updated_pii = user.active_profile.reload.decrypt_pii(user.password)
    expect(updated_pii).to have_attributes(last_name: 'NEWNAME', zipcode: '20405')
  end

  context 'when the user signs in with PIV/CAC, without a password' do
    let(:user) { create(:user, :proofed, :with_piv_or_cac) }

    scenario 'the existing password page asks for it, then the update is applied' do
      visit new_user_session_path
      click_on t('account.login.piv_cac')
      fill_in_piv_cac_credentials_and_submit(user, user.piv_cac_configurations.first.x509_dn_uuid)

      expect(page).to have_current_path(capture_password_path)
      expect(page).to have_content(t('headings.passwords.confirm_for_personal_key'))
      fill_in t('account.index.password'), with: user.password
      click_submit_default

      expect(page).to have_current_path(manage_personal_key_path)
      expect(page).to have_content(t('users.name_update.updated', name: 'FAKEY NEWNAME'))
      expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('NEWNAME')
    end
  end

  context 'when the change does not match the profile' do
    let(:prior_last_name) { 'SOMEONEELSE' }

    scenario 'the change is discarded and the profile is untouched' do
      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(account_path)
      expect(page).to have_content(t('users.name_update.mismatch'))
      expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('MCFAKERSON')
      expect(SecurityEvent.pending_name_updates.where(user:)).to be_empty
    end
  end

  context 'when the profile already has the new name from another verification' do
    let(:dob) { '1990-01-01' }

    before do
      profile = user.active_profile
      pii = profile.decrypt_pii(user.password)
      pii.last_name = 'NEWNAME'
      profile.encrypt_pii(pii, user.password)
      profile.save!
    end

    scenario 'the change is discarded without a new personal key, email or agency credit' do
      recovery_copy = user.active_profile.encrypted_pii_recovery_multi_region

      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(account_path)
      expect(page).not_to have_content(t('users.name_update.mismatch'))
      profile = user.active_profile.reload
      expect(profile.encrypted_pii_recovery_multi_region).to eq(recovery_copy)
      expect(profile.proofing_components.to_h).not_to have_key('name_of_record_update')
      expect(SecurityEvent.pending_name_updates.where(user:)).to be_empty
      expect(ActionMailer::Base.deliveries.map(&:subject))
        .not_to include(t('user_mailer.verified_name_updated.subject', app_name: APP_NAME))
    end
  end

  context 'when the pending change can no longer be decrypted' do
    scenario 'sign-in continues and the profile is untouched' do
      SecurityEvent.pending_name_updates.find_by(user:)
        .update!(encrypted_payload: Base64.strict_encode64('not a ciphertext'))

      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(account_path)
      expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('MCFAKERSON')
    end
  end

  context 'when the feature is disabled' do
    let(:enabled) { false }

    scenario 'nothing changes at sign-in' do
      sign_in_live_with_2fa(user)

      expect(page).to have_current_path(account_path)
      expect(user.active_profile.reload.decrypt_pii(user.password).last_name).to eq('MCFAKERSON')
    end
  end
end
