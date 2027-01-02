require 'rails_helper'

# Where Login.gov differs from OpenID Connect Core 1.0, and where it doesn't. Each difference is
# listed in docs/openid-connect-differences.md. If an example in "differences" fails because the
# behavior now follows the standard, move it to "follows the standard" and update the document.
#
# These are our own checks. They are not the OpenID Foundation's conformance suite.
RSpec.describe 'OpenID Connect Core 1.0' do
  let(:redirect_uri) { 'https://client.example.com/callback' }
  let(:client_key) { OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp.key').read) }
  let(:service_provider) do
    create(
      :service_provider,
      :active,
      redirect_uris: [redirect_uri],
      certs: ['saml_test_sp'],
      pkce: false,
      allow_prompt_login: false,
    )
  end
  let(:request_params) do
    {
      client_id: service_provider.issuer,
      response_type: 'code',
      scope: 'openid email',
      redirect_uri:,
      state: 's' * 22,
      nonce: 'n' * 22,
      acr_values: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
    }
  end
  let(:user) { create(:user, :fully_registered) }
  let(:identity) do
    IdentityLinker.new(user, service_provider).link_identity(
      acr_values: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
      nonce: 'n' * 22,
      rails_session_id: SecureRandom.hex,
      ial: 1,
      scope: 'openid email',
    )
  end

  before do
    allow(IdentityConfig.store).to receive(:openid_connect_redirect).and_return('server_side')
    OutOfBandSessionAccessor.new(identity.rails_session_id).put_empty_user_session(300)
  end

  def authorize(**changes)
    get openid_connect_authorize_path, params: request_params.merge(changes).compact
  end

  def expect_sign_in_page
    expect(response).to redirect_to(new_user_session_url)
  end

  def expect_error(error, description = nil)
    expect(response.location).to start_with(redirect_uri)
    params = UriService.params(response.location)
    expect(params[:error]).to eq(error)
    expect(params[:error_description]).to include(description) if description
  end

  def client_assertion(**changes)
    payload = {
      iss: service_provider.issuer,
      sub: service_provider.issuer,
      aud: api_openid_connect_token_url,
      jti: SecureRandom.hex,
      exp: 5.minutes.from_now.to_i,
    }
    JWT.encode(payload.merge(changes), client_key, 'RS256')
  end

  def redeem(code: identity.session_uuid, **changes)
    post api_openid_connect_token_path, params: {
      grant_type: 'authorization_code',
      code:,
      client_assertion_type: OpenidConnectTokenForm::CLIENT_ASSERTION_TYPE,
      client_assertion: client_assertion,
    }.merge(changes)
    JSON.parse(response.body, symbolize_names: true)
  end

  def id_token_claims(id_token)
    JWT.decode(id_token, Rails.application.config.oidc_public_key, true, algorithm: 'RS256').first
  end

  describe 'follows the standard' do
    it 'accepts a request with everything Login.gov asks for' do
      authorize

      expect_sign_in_page
    end

    {
      display: 'popup',
      ui_locales: 'es',
      claims_locales: 'es',
      login_hint: 'person@example.com',
      id_token_hint: 'not-a-token',
      unknown_parameter: 'value',
      scope: 'openid email address phone unknown_scope',
    }.each do |name, value|
      it "does not fail a request with #{name}" do
        authorize(name => value)

        expect_sign_in_page
      end
    end

    it 'shows its own error page for a redirect_uri that is not registered' do
      authorize(redirect_uri: 'https://other.example.com/callback')

      expect(response).not_to be_redirect
    end

    it 'refuses a request without response_type with an allowed error code' do
      authorize(response_type: nil)

      expect_error('invalid_request')
    end

    it 'redeems a code once, for an ID token with the required claims' do
      code = identity.session_uuid
      body = redeem(code:)

      expect(response).to have_http_status(:ok)
      expect(body).to include(:access_token, token_type: 'Bearer', expires_in: be_positive)
      expect(response.headers['Cache-Control']).to include('no-store')
      expect(id_token_claims(body[:id_token])).to include(
        'iss' => root_url,
        'sub' => identity.uuid,
        'aud' => service_provider.issuer,
        'nonce' => 'n' * 22,
        'exp' => be_positive,
        'iat' => be_positive,
        'auth_time' => be_positive,
      )

      redeem(code:)
      expect(response).to have_http_status(:bad_request)
    end

    it 'returns the same sub from userinfo as in the ID token' do
      body = redeem
      get api_openid_connect_userinfo_path,
          headers: { 'HTTP_AUTHORIZATION' => "Bearer #{body[:access_token]}" }

      expect(JSON.parse(response.body)['sub']).to eq(id_token_claims(body[:id_token])['sub'])
    end

    it 'publishes the metadata that Discovery requires, with the issuer used in ID tokens' do
      get openid_connect_configuration_path

      expect(JSON.parse(response.body)).to include(
        'authorization_endpoint', 'token_endpoint', 'jwks_uri', 'response_types_supported',
        'subject_types_supported', 'id_token_signing_alg_values_supported',
        'issuer' => root_url
      )
    end
  end

  describe 'differences' do
    it 'D1: requires acr_values' do
      authorize(acr_values: nil)

      expect_error('invalid_request', 'Acr values')
    end

    it 'D2: requires state' do
      authorize(state: nil)

      expect_error('invalid_request', 'State')
    end

    it 'D2: requires nonce' do
      authorize(nonce: nil)

      expect_error('invalid_request', 'Nonce')
    end

    it 'D3: refuses a state of 10 characters, which is what the conformance suite sends' do
      authorize(state: 's' * 10)

      expect_error('invalid_request', 'State')
    end

    it 'D3: refuses a nonce of 10 characters, which is what the conformance suite sends' do
      authorize(nonce: 'n' * 10)

      expect_error('invalid_request', 'Nonce')
    end

    it 'D4: refuses prompt=none as invalid, not as login_required' do
      authorize(prompt: 'none')

      expect_error('invalid_request', 'Prompt')
    end

    it 'D5: refuses prompt=login unless the app has it turned on' do
      authorize(prompt: 'login')
      expect_error('invalid_request', 'Prompt')

      service_provider.update!(allow_prompt_login: true)
      authorize(prompt: 'login')
      expect_sign_in_page
    end

    it 'D6: refuses prompt=consent and lists of prompts' do
      ['consent', 'login consent', 'select_account consent'].each do |prompt|
        authorize(prompt:)

        expect_error('invalid_request', 'Prompt')
      end
    end

    it 'D7: does not ask someone who is signed in to sign in again for max_age=0' do
      service_provider.update!(allow_prompt_login: true)
      post new_user_session_path, params: { user: { email: user.email, password: user.password } }

      authorize(max_age: '0')
      expect(response).to redirect_to(user_two_factor_authentication_url)

      # The standard says that max_age=0 is the same as prompt=login
      authorize(prompt: 'login')
      expect_sign_in_page
    end

    it 'D8: has no POST for the authorization endpoint' do
      post openid_connect_authorize_path, params: request_params
      expect(response).to have_http_status(:not_found)
    end

    it 'D9: has no POST for the userinfo endpoint' do
      post api_openid_connect_userinfo_path,
           headers: { 'HTTP_AUTHORIZATION' => "Bearer #{redeem[:access_token]}" }

      expect(response).to have_http_status(:not_found)
    end

    it 'D10: ignores request and request_uri instead of refusing them' do
      authorize(request: 'a.b.c')
      expect_sign_in_page

      authorize(request_uri: 'https://client.example.com/request.jwt')
      expect_sign_in_page
    end

    it 'D11: answers a bad token request with a sentence instead of an error code' do
      expect(redeem(code: 'wrong')[:error]).not_to eq('invalid_grant')
      expect(redeem(grant_type: 'password')[:error]).not_to eq('unsupported_grant_type')
      expect(redeem(client_assertion: 'wrong')[:error]).not_to eq('invalid_client')

      expect(redeem(code: 'wrong')[:error])
        .to include(t('openid_connect.token.errors.invalid_code'))
    end

    it 'D12: sends no WWW-Authenticate header when userinfo refuses a token' do
      get api_openid_connect_userinfo_path, headers: { 'HTTP_AUTHORIZATION' => 'Bearer wrong' }

      expect(response).to have_http_status(:unauthorized)
      expect(response.headers).not_to have_key('WWW-Authenticate')
    end

    it 'D13: answers invalid_request for a response_type it does not support' do
      authorize(response_type: 'id_token')

      expect_error('invalid_request', 'Response type')
    end
  end
end
