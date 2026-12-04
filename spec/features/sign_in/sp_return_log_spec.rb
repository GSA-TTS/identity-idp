require 'rails_helper'

RSpec.feature 'SP return logs' do
  include SamlAuthHelper
  include OidcAuthHelper

  it 'updates user id after user authenticates so we can track any user back to issuer', :email do
    user = create(:user, :with_phone)
    visit_idp_from_sp_with_ial1(:oidc)
    fill_in_credentials_and_submit(user.email, user.password)
    click_button t('forms.buttons.submit.default')
    fill_in 'code', with: user.reload.direct_otp
    click_button t('forms.buttons.submit.default')
    click_agree_and_continue

    expect(SpReturnLog.count).to eq(1)
    expect(SpReturnLog.first.user_id).to eq(user.id)
  end

  context 'when user visits several SAML and OIDC SPs multiple times in the same session' do
    it 'always logs the correct SP in SP Return logs' do
      user = create(:user, :with_phone)

      visit_saml_authn_request_url
      sign_in_via_branded_page(user)
      click_submit_default
      click_agree_and_continue
      click_submit_default_twice

      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'http://localhost:3000'

      visit_idp_from_sp_with_ial1(:oidc)
      click_agree_and_continue

      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'

      visit_saml_authn_request_url

      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'http://localhost:3000'
    end
  end

  context 'when user goes back and forth between two OIDC SPs in the same session' do
    it 'always logs the correct SP in SP Return logs' do
      user = create(:user, :with_phone)

      visit_idp_from_sp_with_ial1(:oidc)
      fill_in_credentials_and_submit(user.email, user.password)
      click_button t('forms.buttons.submit.default')
      fill_in 'code', with: user.reload.direct_otp
      click_button t('forms.buttons.submit.default')
      click_agree_and_continue

      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'

      visit_idp_from_sp_with_ial1_aal2(:oidc)
      click_agree_and_continue

      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_sp_with_ial1(:oidc)

      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'

      visit_idp_from_sp_with_ial1_aal2(:oidc)

      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'
    end
  end

  context 'when user goes back and forth between two SAML SPs in the same session' do
    it 'always logs the correct SP in SP Return logs' do
      user = create(:user, :with_phone)

      visit_saml_authn_request_url
      sign_in_via_branded_page(user)
      click_submit_default
      click_agree_and_continue
      click_submit_default_twice

      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'http://localhost:3000'

      visit_saml_authn_request_url(overrides: { issuer: sp1_issuer })
      click_agree_and_continue
      click_submit_default_twice

      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'https://rp1.serviceprovider.com/auth/saml/metadata'

      visit_saml_authn_request_url

      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'http://localhost:3000'
    end
  end

  context 'when user visits OIDC SP then SAML then back to OIDC in the same session' do
    it 'always logs the correct SP in SP Return logs' do
      user = create(:user, :with_phone)

      visit_idp_from_sp_with_ial1(:oidc)
      fill_in_credentials_and_submit(user.email, user.password)
      click_button t('forms.buttons.submit.default')
      fill_in 'code', with: user.reload.direct_otp
      click_button t('forms.buttons.submit.default')
      click_agree_and_continue

      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'

      visit_saml_authn_request_url
      click_agree_and_continue
      click_submit_default_twice

      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'http://localhost:3000'

      visit_idp_from_sp_with_ial1(:oidc)

      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'

      visit_saml_authn_request_url

      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'http://localhost:3000'
    end
  end

  context 'when user goes back and forth between IALMAX and LOA1 OIDC SPs in the same session' do
    it 'always logs the correct SP in SP Return logs' do
      allow(IdentityConfig.store).to receive(:allowed_ialmax_providers)
        .and_return(['urn:gov:gsa:openidconnect:sp:server'])
      user = create(:user, :with_phone)
      visit_idp_from_oidc_sp_with_ialmax
      fill_in_credentials_and_submit(user.email, user.password)
      click_button t('forms.buttons.submit.default')
      fill_in 'code', with: user.reload.direct_otp
      click_button t('forms.buttons.submit.default')
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'
      visit_idp_from_oidc_sp_with_loa1
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'
      visit_idp_from_oidc_sp_with_ialmax(prompt: 'select_account')
      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'
      visit_idp_from_oidc_sp_with_loa1
      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'
    end
  end

  context 'when user goes back and forth between IALMAX and IAL1 OIDC SPs in the same session' do
    it 'always logs the correct SP in SP Return logs' do
      allow(IdentityConfig.store).to receive(:allowed_ialmax_providers)
        .and_return(['urn:gov:gsa:openidconnect:sp:server'])
      user = create(:user, :with_phone)
      visit_idp_from_oidc_sp_with_ialmax
      fill_in_credentials_and_submit(user.email, user.password)
      click_button t('forms.buttons.submit.default')
      fill_in 'code', with: user.reload.direct_otp
      click_button t('forms.buttons.submit.default')
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'
      visit_idp_from_sp_with_ial1(:oidc)
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'
      visit_idp_from_oidc_sp_with_ialmax(prompt: 'select_account')
      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'
      visit_idp_from_sp_with_ial1(:oidc)
      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_ial1'
    end
  end

  # The scenarios below exercise returning to an IALMAX SP after visiting an SP
  # that requests identity verification. They complement the auth-only cases
  # above: because the user is already verified, the identity-proofing flavor of
  # the other SP (basic IdV, facial-match-preferred, facial-match-required) does
  # not change the handoff/return path, so each visit must still produce its own
  # SP Return log attributed to the correct issuer.
  context 'when user goes back and forth between IALMAX and a basic IdV OIDC SP' do
    it 'always logs the correct SP in SP Return logs' do
      allow(IdentityConfig.store).to receive(:allowed_ialmax_providers)
        .and_return(['urn:gov:gsa:openidconnect:sp:server'])
      user = create(:profile, :active, :verified, pii: { ssn: '123456789' }).user
      create(:phone_configuration, user: user)

      visit_idp_from_oidc_sp_with_ialmax
      fill_in_credentials_and_submit(user.email, user.password)
      fill_in_code_with_last_phone_otp
      click_submit_default
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_ial2_oidc_sp(client_id: 'urn:gov:gsa:openidconnect:sp:server_two')
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_two'

      visit_idp_from_oidc_sp_with_ialmax(prompt: 'select_account')
      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_ial2_oidc_sp(client_id: 'urn:gov:gsa:openidconnect:sp:server_two')
      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_two'
    end
  end

  context 'when user goes back and forth between IALMAX and a facial-match-preferred OIDC SP' do
    it 'always logs the correct SP in SP Return logs' do
      allow(IdentityConfig.store).to receive(:allowed_ialmax_providers)
        .and_return(['urn:gov:gsa:openidconnect:sp:server'])
      allow(IdentityConfig.store).to receive(:facial_match_preferred_on_connected_accounts)
        .and_return(true)
      user = create(
        :profile, :active, :verified, :facial_match_proof,
        pii: { ssn: '123456789' }
      ).user
      create(:phone_configuration, user: user)

      visit_idp_from_oidc_sp_with_ialmax
      fill_in_credentials_and_submit(user.email, user.password)
      fill_in_code_with_last_phone_otp
      click_submit_default
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_ial2_oidc_sp(
        client_id: 'urn:gov:gsa:openidconnect:sp:server_two',
        acr_values: Saml::Idp::Constants::IAL2_BIO_PREFERRED_AUTHN_CONTEXT_CLASSREF,
      )
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_two'

      visit_idp_from_oidc_sp_with_ialmax(prompt: 'select_account')
      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_ial2_oidc_sp(
        client_id: 'urn:gov:gsa:openidconnect:sp:server_two',
        acr_values: Saml::Idp::Constants::IAL2_BIO_PREFERRED_AUTHN_CONTEXT_CLASSREF,
      )
      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_two'
    end
  end

  context 'when user goes back and forth between IALMAX and a facial-match-required OIDC SP' do
    it 'always logs the correct SP in SP Return logs' do
      allow(IdentityConfig.store).to receive(:allowed_ialmax_providers)
        .and_return(['urn:gov:gsa:openidconnect:sp:server'])
      user = create(
        :profile, :active, :verified, :facial_match_proof,
        pii: { ssn: '123456789' }
      ).user
      create(:phone_configuration, user: user)

      visit_idp_from_oidc_sp_with_ialmax
      fill_in_credentials_and_submit(user.email, user.password)
      fill_in_code_with_last_phone_otp
      click_submit_default
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(1)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_ial2_oidc_sp(
        client_id: 'urn:gov:gsa:openidconnect:sp:server_two',
        facial_match_required: true,
      )
      click_agree_and_continue
      expect(SpReturnLog.count).to eq(2)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_two'

      visit_idp_from_oidc_sp_with_ialmax(prompt: 'select_account')
      expect(SpReturnLog.count).to eq(3)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server'

      visit_idp_from_ial2_oidc_sp(
        client_id: 'urn:gov:gsa:openidconnect:sp:server_two',
        facial_match_required: true,
      )
      expect(SpReturnLog.count).to eq(4)
      expect(SpReturnLog.last.issuer).to eq 'urn:gov:gsa:openidconnect:sp:server_two'
    end
  end
end
