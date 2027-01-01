require 'rails_helper'

# A passkey that supports the WebAuthn PRF extension opens the user's encrypted profile attributes
# and site key, so signing in with it alone reaches partners that need them, with no password.
#
# Passkeys are created and used by Chrome's virtual authenticator, which evaluates the PRF.
RSpec.feature 'passkey unlock', :js do
  include VirtualPasskeyHelper
  include OidcAuthHelper
  include IdvHelper
  include DocAuthHelper
  include SiteKeyHelper
  include DpopHelper

  let(:user) { create(:user, :proofed) }
  let(:prf) { true }

  before do
    allow(FeatureManagement).to receive(:passkey_sign_in_enabled?).and_return(true)
    allow(FeatureManagement).to receive(:passkey_unlock_enabled?).and_return(true)
    use_localhost_for_webauthn
    visit root_path
    @authenticator_id = add_virtual_passkey_authenticator(prf:)
  end

  after do
    remove_virtual_passkey_authenticator(@authenticator_id) if @authenticator_id
    reset_app_host
  end

  def sign_in_with_passkey_at_ial2_partner
    sign_out_keeping_passkeys
    visit_idp_from_sp_with_ial2(:oidc)
    sign_in_with_virtual_passkey
  end

  it 'reaches a partner that asks for verified attributes without asking for the password' do
    sign_in_and_add_virtual_passkey(user)
    expect(WebauthnUnlockWrap.count).to eq(1)

    sign_in_with_passkey_at_ial2_partner

    expect(page).to have_current_path(sign_up_completed_path, wait: 10)
    expect(page).to have_content(Idp::Constants::MOCK_IDV_APPLICANT[:first_name])
    click_agree_and_continue
    expect(oidc_redirect_url).to start_with('http://localhost:7654/auth/result')
  end

  it 'keeps working after the password is changed' do
    sign_in_and_add_virtual_passkey(user)

    visit manage_password_path
    new_password = 'a really long new password'
    fill_in t('forms.passwords.edit.labels.password'), with: new_password
    fill_in t('components.password_confirmation.confirm_label'), with: new_password
    click_button 'Update'
    # Re-encrypting the profile under the new password issues a new personal key.
    expect(page).to have_current_path(manage_personal_key_path, wait: 10)
    expect(user.reload.valid_password?(new_password)).to eq(true)

    sign_in_with_passkey_at_ial2_partner

    expect(page).to have_current_path(sign_up_completed_path, wait: 10)
  end

  context 'with an account that has no password' do
    let(:user) { create(:user, :fully_registered) }

    it 'finishes verifying with the passkey, which alone reaches a partner from then on' do
      sign_in_and_add_virtual_passkey(user)
      # As an account made from an ID in the native app starts out
      user.update!(encrypted_password_digest: '', encrypted_password_digest_multi_region: nil)
      sign_out_keeping_passkeys
      visit_idp_from_sp_with_ial2(:oidc)
      sign_in_with_virtual_passkey
      expect(page).to have_current_path(idv_welcome_path, wait: 10)
      complete_all_doc_auth_steps_before_password_step

      expect(page).to have_content(t('passkey_unlock.protect.info', app_name: APP_NAME))
      click_button t('nds.webauthn_verification.platform_button')
      expect(page).to have_current_path(idv_personal_key_path, wait: 10)
      expect(user.active_profile.encrypted_pii_multi_region).to be_nil

      sign_in_with_passkey_at_ial2_partner

      expect(page).to have_current_path(sign_up_completed_path, wait: 10)
      expect(page).to have_content(Idp::Constants::MOCK_IDV_APPLICANT[:first_name])
    end
  end

  context 'when the passkey does not support the PRF extension' do
    let(:prf) { false }

    it 'asks for the password, as for PIV/CAC' do
      sign_in_and_add_virtual_passkey(user)
      expect(WebauthnUnlockWrap.count).to eq(0)

      sign_in_with_passkey_at_ial2_partner

      expect(page).to have_current_path(capture_password_path, wait: 10)
      fill_in t('account.index.password'), with: user.password
      click_button t('forms.buttons.submit.default')
      expect(page).to have_current_path(sign_up_completed_path, wait: 10)
    end
  end

  context 'with a partner that asks for the site key' do
    let(:user) { create(:user, :fully_registered) }
    let(:redirect_uri) { 'http://localhost:7654/auth/result' }
    let(:service_provider) do
      create(
        :service_provider,
        :active,
        issuer: 'urn:gov:gsa:openidconnect:sp:site_key_passkey',
        pkce: true,
        ial: 1,
        redirect_uris: [redirect_uri],
      )
    end
    let(:dpop_key) { OpenSSL::PKey::EC.generate('prime256v1') }

    before do
      allow_site_keys_for(service_provider)
      create_site_key(user)
    end

    def visit_site_key_partner
      verifier = SecureRandom.urlsafe_base64(32)
      visit openid_connect_authorize_path(
        client_id: service_provider.issuer,
        response_type: 'code',
        acr_values: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
        scope: 'openid email site_key',
        redirect_uri:,
        state: SecureRandom.hex(16),
        nonce: SecureRandom.hex(16),
        code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
        code_challenge_method: 'S256',
        dpop_jkt: dpop_thumbprint(dpop_key),
      )
    end

    it 'releases the site key without asking for the password' do
      sign_in_and_add_virtual_passkey(user)
      expect(user.site_key.reload.encrypted_private_key_unlock_key).to be_present

      sign_out_keeping_passkeys
      visit_site_key_partner
      sign_in_with_virtual_passkey
      click_agree_and_continue_optional

      expect(page).to have_current_path(/\Ahttp:\/\/localhost:7654\/auth\/result\?code=/, url: true)
    end
  end
end
