require 'rails_helper'

# Someone signs in to the native app with a passkey and nothing else. Every post here carries a real
# key attestation from certificates made for the test, and a real signature from a software passkey.
RSpec.describe 'native app passkey sign-in' do
  include AppAttestationHelper
  include PasskeyHelper

  let(:path) { '/api/app/passkey_sign_in' }
  let(:package_name) { 'gov.example' }
  let(:fingerprint) { (['AB:CD:EF:01:23:45:67:89'] * 4).join(':') }
  let(:phone_key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:settings) { {} }
  let(:user) { create(:user) }
  let!(:passkey) { create_passkey(user:) }
  let(:analytics) { FakeAnalytics.new }

  # As it is outside of tests: a post that needs a CSRF token and has none is refused
  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      native_app_passkey_sign_in_enabled: true,
      native_app_attestation_enabled: true,
      native_app_attestation_android_root_certificates: [attestation_root.last.to_pem],
      native_app_android_apps: [
        { 'package_name' => package_name, 'sha256_cert_fingerprints' => [fingerprint] },
      ],
      **settings,
    )
    allow(PasskeyLoginForm).to receive(:domain_name).and_return(PasskeyHelper::PASSKEY_DOMAIN_NAME)
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(analytics)
  end

  def ask
    get path
    expect(response).to have_http_status(:ok), -> { response.body }
    response.parsed_body
  end

  # What the phone signs, as the app sends it
  def assertion_for(asked, **)
    challenge = Base64.urlsafe_decode64(asked.dig('public_key', 'challenge')).bytes
    passkey.assertion(challenge:, **)
  end

  def answer(nonce:, attested: true, headers: {}, **assertion)
    body = { nonce:, **assertion }.to_json
    headers = headers.merge('X-Login-App-Attestation' => attestation(nonce, body)) if attested
    post path, params: body, headers: { 'CONTENT_TYPE' => 'application/json', **headers }
    response.parsed_body
  end

  def attestation(challenge, body)
    client_data = {
      challenge:,
      method: 'POST',
      path:,
      body_sha256: OpenSSL::Digest::SHA256.hexdigest(body),
      iat: Time.zone.now.to_i,
    }.to_json
    payload = {
      platform: 'android',
      key_id: android_key_id(phone_key),
      client_data: Base64.urlsafe_encode64(client_data, padding: false),
      assertion: android_assertion(key: phone_key, client_data:),
      attestation: android_attestation(
        key: phone_key,
        package_name:,
        signing_digest: fingerprint.delete(':').downcase,
        client_data:,
      ),
    }
    "v1.#{Base64.urlsafe_encode64(payload.to_json, padding: false)}"
  end

  def sign_in_with_passkey(**)
    asked = ask
    answer(nonce: asked['nonce'], **assertion_for(asked, **))
  end

  it 'asks for any passkey that the phone holds, and for the phone to check who holds it' do
    asked = ask

    expect(asked).to match(
      'nonce' => be_present,
      'expires_in' => 300,
      'public_key' => {
        'challenge' => be_present,
        'rp_id' => host,
        'allow_credentials' => [],
        'user_verification' => 'required',
      },
    )
    expect(ask).not_to eq(asked)
  end

  context 'when a passkey can open what a password opens' do
    let(:settings) { { feature_passkey_unlock_enabled: true } }

    it 'asks for a PRF result at the same salt as the website' do
      salt = ask.dig('public_key', 'prf_salt')

      expect(Base64.urlsafe_decode64(salt))
        .to eq(Base64.strict_decode64(UnlockKeys::Vault.prf_salt))
    end
  end

  it 'signs the person in' do
    expect(sign_in_with_passkey).to eq('signed_in' => true, 'next' => '/account')
    expect(response).to have_http_status(:ok)
    expect(analytics).to have_logged_event(
      :passkey_sign_in_submitted, hash_including(success: true, native_app: true)
    )
    expect(user.events.map(&:event_type)).to eq(['sign_in_after_2fa'])

    get '/account'
    expect(response).to have_http_status(:ok)
    expect(controller.current_user).to eq(user)
  end

  context 'with an account that has no email address or password' do
    let(:user) { create(:user, email: nil, password: nil) }

    it 'signs the person in, and asks for the rules of use when they have not accepted them' do
      expect(sign_in_with_passkey).to eq('signed_in' => true, 'next' => '/rules_of_use')
      expect(controller.current_user).to eq(user)
    end
  end

  it 'goes on to the website that sent the person' do
    request_path = openid_connect_authorize_path(
      client_id: 'urn:gov:gsa:openidconnect:sp:server_ial1',
      response_type: 'code',
      acr_values: Saml::Idp::Constants::IAL1_AUTHN_CONTEXT_CLASSREF,
      scope: 'openid email',
      redirect_uri: 'http://localhost:7654/auth/result',
      state: SecureRandom.hex,
      nonce: SecureRandom.hex,
    )
    get request_path

    expect(sign_in_with_passkey).to eq('signed_in' => true, 'next' => request_path)
  end

  it 'leaves the account that was signed in before' do
    sign_in_with_passkey
    other = create_passkey(user: create(:user))
    asked = ask
    challenge = Base64.urlsafe_decode64(asked.dig('public_key', 'challenge')).bytes

    expect(answer(nonce: asked['nonce'], **other.assertion(challenge:))['signed_in']).to eq(true)
    expect(controller.current_user).to eq(other.webauthn_configuration.user)
  end

  it 'takes an answer once' do
    asked = ask
    signed = assertion_for(asked)
    answer(nonce: asked['nonce'], **signed)

    expect(answer(nonce: asked['nonce'], **signed)).to eq('signed_in' => false, 'error' => 'nonce')
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'refuses an answer to nothing, to another nonce, or after too long' do
    expect(answer(nonce: '', **passkey.assertion)['error']).to eq('nonce')
    asked = ask
    expect(answer(nonce: 'other', **assertion_for(asked))['error']).to eq('nonce')
    asked = ask
    travel_to(6.minutes.from_now) do
      expect(answer(nonce: asked['nonce'], **assertion_for(asked))['error']).to eq('nonce')
    end
    expect(controller.current_user).to be_nil
  end

  it 'refuses a request that the app on a real phone did not sign' do
    asked = ask

    expect(answer(nonce: asked['nonce'], attested: false, **assertion_for(asked)))
      .to eq('error' => 'attestation')
    expect(response).to have_http_status(:forbidden)
    expect(controller.current_user).to be_nil
  end

  it 'says that no account has the passkey' do
    passkey.webauthn_configuration.destroy!

    expect(sign_in_with_passkey).to eq('signed_in' => false, 'error' => 'passkey_unknown')
    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses a passkey when the phone did not check who holds it' do
    expect(sign_in_with_passkey(user_verified: false))
      .to eq('signed_in' => false, 'error' => 'passkey_unverified')
    expect(response).to have_http_status(:unauthorized)
    expect(controller.current_user).to be_nil
  end

  it 'refuses an answer to another challenge' do
    asked = ask

    expect(answer(nonce: asked['nonce'], **passkey.assertion))
      .to eq('signed_in' => false, 'error' => 'passkey_invalid')
    expect(response).to have_http_status(:unauthorized)
  end

  context 'with an account that is locked' do
    let(:user) { create(:user, second_factor_locked_at: Time.zone.now) }

    it 'says to wait' do
      expect(sign_in_with_passkey).to eq('signed_in' => false, 'error' => 'rate_limited')
      expect(response).to have_http_status(:too_many_requests)
      expect(controller.current_user).to be_nil
    end
  end

  it 'signs nobody in to a banned account, and says where that is explained' do
    user.sign_in_restrictions.create!

    expect(sign_in_with_passkey)
      .to eq('signed_in' => false, 'error' => 'banned', 'next' => '/restricted')
    expect(response).to have_http_status(:unauthorized)
    expect(controller.current_user).to be_nil
  end

  # Android names the app in what the passkey signs, and not the website
  context 'with a passkey used in the Android app' do
    let(:signing_digest) { Base64.urlsafe_encode64([fingerprint.delete(':')].pack('H*')) }
    let(:android) do
      WebAuthn::FakeClient.new(
        "android:apk-key-hash:#{signing_digest.delete('=')}",
        authenticator: passkey.client.send(:authenticator), encoding: :base64,
      )
    end

    def sign_in_on_android
      asked = ask
      used = android.get(
        challenge: Base64.strict_encode64(
          Base64.urlsafe_decode64(asked.dig('public_key', 'challenge')),
        ),
        rp_id: 'localhost',
        user_verified: true,
      )
      answer(
        nonce: asked['nonce'],
        credential_id: used['rawId'],
        authenticator_data: used.dig('response', 'authenticatorData'),
        client_data_json: used.dig('response', 'clientDataJSON'),
        signature: used.dig('response', 'signature'),
      )
    end

    it 'refuses it unless passkeys from the apps are turned on' do
      expect(sign_in_on_android['error']).to eq('passkey_invalid')
    end

    context 'when passkeys from the apps are turned on' do
      let(:settings) { { webauthn_native_app_origins_enabled: true } }

      it 'signs the person in' do
        expect(sign_in_on_android['signed_in']).to eq(true)
      end

      it 'still takes a passkey that names the website, as an iPhone does' do
        expect(sign_in_with_passkey['signed_in']).to eq(true)
      end
    end
  end

  context 'when it is turned off' do
    let(:settings) { { native_app_passkey_sign_in_enabled: false } }

    it 'is not there' do
      get path
      expect(response).to have_http_status(:not_found)
      answer(nonce: 'nonce', **passkey.assertion)
      expect(response).to have_http_status(:not_found)
    end
  end

  context 'when the app is too old' do
    let(:settings) { { passport_chip_minimum_app_version: '2.0' } }

    it 'says which version is needed' do
      get path, headers: { 'X-Login-App-Version' => '1.9' }

      expect(response).to have_http_status(:upgrade_required)
      expect(response.parsed_body)
        .to include('error' => 'upgrade_required', 'minimum_version' => '2.0')
    end
  end
end
