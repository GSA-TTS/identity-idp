# Helpers for feature specs that use Chrome's virtual WebAuthn authenticator (Chrome DevTools
# Protocol, WebAuthn domain), so that passkeys are created and used by the browser itself,
# including the PRF extension (`hasPrf`), rather than by a replaced `navigator.credentials`.
#
# WebAuthn needs a domain name rather than an IP address, so the application is visited at
# localhost on the Capybara server's port.
module VirtualPasskeyHelper
  def use_localhost_for_webauthn
    server = Capybara.current_session.server
    domain_name = "localhost:#{server.port}"
    Capybara.app_host = "http://#{domain_name}"
    allow(IdentityConfig.store).to receive(:domain_name).and_return(domain_name)
    url_options = ApplicationController.default_url_options.merge(host: domain_name)
    self.default_url_options = url_options
    allow(Rails.application.routes).to receive(:default_url_options).and_return(url_options)
  end

  def reset_app_host
    Capybara.app_host = nil
  end

  # Adds a platform authenticator (face or touch unlock) that verifies the user and approves every
  # request, optionally supporting the PRF extension.
  # @return [String] the authenticator's ID
  def add_virtual_passkey_authenticator(prf:)
    browser = page.driver.browser
    browser.execute_cdp('WebAuthn.enable', enableUI: false)
    browser.execute_cdp(
      'WebAuthn.addVirtualAuthenticator',
      options: {
        protocol: 'ctap2',
        ctap2Version: 'ctap2_1',
        transport: 'internal',
        hasResidentKey: true,
        hasUserVerification: true,
        isUserVerified: true,
        hasPrf: prf,
        automaticPresenceSimulation: true,
      },
    )['authenticatorId']
  end

  # Chrome allows one platform authenticator per browser, and it outlives a session reset.
  def remove_virtual_passkey_authenticator(authenticator_id)
    page.driver.browser.execute_cdp(
      'WebAuthn.removeVirtualAuthenticator', authenticatorId: authenticator_id
    )
  end

  # Signs out by clearing the browser's cookies. The virtual authenticator keeps its passkeys.
  def sign_out_keeping_passkeys
    page.driver.browser.execute_cdp('Network.clearBrowserCookies')
  end

  # Signs in with the password and a text message code, then adds face or touch unlock, which the
  # virtual authenticator creates.
  def sign_in_and_add_virtual_passkey(user)
    sign_in_live_with_2fa(user)
    visit webauthn_setup_path(platform: true)
    click_button t('forms.webauthn_platform_setup.continue')
    expect(page).to have_content(t('notices.webauthn_platform_configured'), wait: 10)
    expect(user.reload.webauthn_configurations.platform_authenticators.count).to eq(1)
  end

  # The virtual authenticator approves every request, including the passkey autofill request the
  # sign-in page starts as soon as it loads, so the passkey may already have been used. Otherwise
  # the button is used.
  def sign_in_with_virtual_passkey
    return if page.has_no_current_path?(new_user_session_path, wait: 2)

    click_button t('account.login.passkey')
    expect(page).to have_no_current_path(new_user_session_path, wait: 10)
  end
end
