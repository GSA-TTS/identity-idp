require 'rails_helper'

RSpec.describe 'OpenID Connect client_credentials grant' do
  include Rails.application.routes.url_helpers

  let(:client_id) { 'urn:gov:gsa:openidconnect.profiles:sp:sso:agency:machine' }
  let(:audience) { 'https://api.example.gov' }
  let(:feature_enabled) { true }
  let(:clients) do
    [{ 'issuer' => client_id,
       'scopes' => %w[records:read records:write],
       'audiences' => [audience] }]
  end
  let!(:service_provider) do
    create(:service_provider, :active, issuer: client_id, certs: ['saml_test_sp'], pkce: nil)
  end
  let(:client_private_key) do
    OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp.key').read)
  end
  let(:assertion_payload) do
    {
      iss: client_id,
      sub: client_id,
      aud: api_openid_connect_token_url,
      jti: SecureRandom.uuid,
      iat: Time.zone.now.to_i,
      exp: 2.minutes.from_now.to_i,
    }
  end
  let(:params) do
    {
      grant_type: 'client_credentials',
      client_id:,
      client_assertion: JWT.encode(assertion_payload, client_private_key, 'RS256'),
      client_assertion_type: ClientCredentials::Constants::CLIENT_ASSERTION_TYPE,
      scope: 'records:read',
      audience:,
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:feature_client_credentials_enabled)
      .and_return(feature_enabled)
    allow(IdentityConfig.store).to receive(:client_credentials_clients).and_return(clients)
    @analytics = FakeAnalytics.new
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(@analytics)
  end

  def json
    JSON.parse(response.body)
  end

  def request_token(request_params = params)
    post api_openid_connect_token_path, params: request_params
  end

  def published_jwks
    get api_openid_connect_certs_path
    JWT::JWK::Set.new(JSON.parse(response.body))
  end

  it 'issues a machine token that verifies with the published JWKS and has no user claims' do
    request_token

    expect(response).to have_http_status(:ok)
    expect(response.headers['Cache-Control']).to include('no-store')
    expect(json.keys).to match_array(%w[access_token token_type expires_in scope])
    expect(json).to include(
      'token_type' => 'Bearer', 'expires_in' => 300,
      'scope' => 'records:read'
    )
    access_token = json['access_token']

    payload, headers = JWT.decode(
      access_token, nil, true,
      algorithms: ['RS256'], jwks: published_jwks,
      iss: root_url, verify_iss: true,
      aud: audience, verify_aud: true
    )

    expect(headers['typ']).to eq('at+jwt')
    expect(payload.keys).to match_array(%w[iss sub client_id aud scope iat nbf exp jti])
    expect(payload).to include(
      'sub' => client_id, 'client_id' => client_id,
      'scope' => 'records:read'
    )
    expect(payload['exp'] - payload['iat']).to eq(300)
  end

  it 'logs the issuance without secrets' do
    request_token

    expect(@analytics).to have_logged_event(
      :openid_connect_client_credentials_token,
      hash_including(
        success: true,
        client_id:,
        audience:,
        scope: 'records:read',
        expires_in: 300,
      ),
    )
    event = @analytics.events[:openid_connect_client_credentials_token].first
    expect(event.values.map(&:to_s)).not_to include(params[:client_assertion])
    expect(event.values.map(&:to_s)).not_to include(json['access_token'])
    expect(@analytics).not_to have_logged_event('OpenID Connect: token')
  end

  it 'does not touch any user record' do
    expect { request_token }.not_to change {
      [User.count, ServiceProviderIdentity.count, SpReturnLog.count]
    }
    expect(response).to have_http_status(:ok)
  end

  context 'when the feature flag is off' do
    let(:feature_enabled) { false }

    it 'is unsupported_grant_type' do
      request_token

      expect(response).to have_http_status(:bad_request)
      expect(json['error']).to eq('unsupported_grant_type')
      expect(json).not_to have_key('access_token')
    end
  end

  context 'when the client is not opted in' do
    let(:clients) { [] }

    it 'is unauthorized_client' do
      request_token

      expect(response).to have_http_status(:bad_request)
      expect(json['error']).to eq('unauthorized_client')
      expect(@analytics).to have_logged_event(
        :openid_connect_client_credentials_token,
        hash_including(success: false, oauth_error_code: 'unauthorized_client'),
      )
      expect(@analytics).to have_logged_event(:sp_integration_errors_present)
    end
  end

  context 'with a bad client assertion' do
    {
      'signed by an unregistered key' => -> { {} },
      'expired' => -> { { iat: 10.minutes.ago.to_i, exp: 5.minutes.ago.to_i } },
      'for the wrong audience' => -> { { aud: 'https://example.com/other/token' } },
    }.each do |description, overrides|
      context description do
        let(:client_private_key) do
          name = description.start_with?('signed') ? 'saml_test_sp2' : 'saml_test_sp'
          OpenSSL::PKey::RSA.new(Rails.root.join('keys', "#{name}.key").read)
        end

        before { assertion_payload.merge!(instance_exec(&overrides)) }

        it 'is invalid_client with a 401' do
          request_token

          expect(response).to have_http_status(:unauthorized)
          expect(json['error']).to eq('invalid_client')
        end
      end
    end
  end

  context 'with a replayed client assertion' do
    it 'refuses the second request' do
      request_token
      expect(response).to have_http_status(:ok)

      request_token
      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('invalid_client')
    end
  end

  context 'with scopes' do
    it 'narrows the token to the requested scopes' do
      request_token(params.merge(scope: 'records:write'))

      expect(json['scope']).to eq('records:write')
    end

    it 'grants every registered scope when none is requested' do
      request_token(params.except(:scope))

      expect(json['scope']).to eq('records:read records:write')
    end

    it 'refuses a scope the client is not registered for' do
      request_token(params.merge(scope: 'records:read openid email'))

      expect(response).to have_http_status(:bad_request)
      expect(json['error']).to eq('invalid_scope')
    end
  end

  describe 'rate limiting' do
    let(:limit) { IdentityConfig.store.client_credentials_requests_per_client_id_limit }

    def signed_request(ip:, key: client_private_key)
      payload = assertion_payload.merge(jti: SecureRandom.uuid)
      post api_openid_connect_token_path,
           params: params.merge(client_assertion: JWT.encode(payload, key, 'RS256')),
           headers: { REMOTE_ADDR: ip }
    end

    it 'limits one client across addresses' do
      limit.times do |i|
        signed_request(ip: "1.2.3.#{i + 1}")
        expect(response).to have_http_status(:ok)
      end

      signed_request(ip: '1.2.3.200')
      expect(response).to have_http_status(:too_many_requests)
      expect(json).to eq(
        'error' => 'temporarily_unavailable',
        'error_description' => 'Client has made too many token requests',
      )
    end

    it "does not count requests that someone else makes in the client's name" do
      stranger_key = OpenSSL::PKey::RSA.new(2048)
      (limit + 1).times do |i|
        signed_request(ip: "1.2.3.#{i + 1}", key: stranger_key)
        expect(response).to have_http_status(:unauthorized)
      end

      signed_request(ip: '1.2.3.200')
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'discovery' do
    it 'advertises the grant when the flag is on' do
      get '/.well-known/openid-configuration'

      expect(json['grant_types_supported']).to eq(%w[authorization_code client_credentials])
    end

    context 'when the flag is off' do
      let(:feature_enabled) { false }

      it 'does not advertise the grant' do
        get '/.well-known/openid-configuration'

        expect(json['grant_types_supported']).to eq(%w[authorization_code])
      end
    end
  end
end
