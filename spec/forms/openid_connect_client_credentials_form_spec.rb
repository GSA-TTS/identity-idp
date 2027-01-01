require 'rails_helper'

RSpec.describe OpenidConnectClientCredentialsForm do
  include Rails.application.routes.url_helpers

  subject(:form) { described_class.new(params) }

  let(:client_id) { 'urn:gov:gsa:openidconnect.profiles:sp:sso:agency:machine' }
  let(:audience) { 'https://api.example.gov' }
  let(:token_url) { api_openid_connect_token_url }
  let(:allowed_scopes) { %w[records:read records:write] }
  let(:allowed_audiences) { [audience] }
  let(:service_provider_traits) { { pkce: nil, active: true } }
  let!(:service_provider) do
    create(:service_provider, issuer: client_id, certs: ['saml_test_sp'], **service_provider_traits)
  end
  let(:client_private_key) do
    OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp.key').read)
  end
  let(:assertion_payload) do
    {
      iss: client_id,
      sub: client_id,
      aud: token_url,
      jti: SecureRandom.uuid,
      iat: Time.zone.now.to_i,
      exp: 2.minutes.from_now.to_i,
    }
  end
  let(:client_assertion) { JWT.encode(assertion_payload, client_private_key, 'RS256') }
  let(:params) do
    {
      grant_type: 'client_credentials',
      client_id:,
      client_assertion:,
      client_assertion_type: ClientCredentials::Constants::CLIENT_ASSERTION_TYPE,
      scope: 'records:read',
      audience:,
      token_url:,
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:feature_client_credentials_enabled).and_return(true)
    allow(IdentityConfig.store).to receive(:client_credentials_clients).and_return(
      [{ 'issuer' => client_id, 'scopes' => allowed_scopes, 'audiences' => allowed_audiences }],
    )
    allow(IdentityConfig.store).to receive(:validate_private_key_jwt_exp_and_jti)
      .and_return(false)
  end

  def oauth_error
    form.response[:error]
  end

  describe '#response' do
    it 'issues a signed machine access token with the requested scope' do
      expect(form.valid?).to eq(true)
      expect(form.http_status).to eq(:ok)

      response = form.response
      expect(response).to include(token_type: 'Bearer', expires_in: 300, scope: 'records:read')
      expect(response).not_to have_key(:id_token)
      expect(response).not_to have_key(:refresh_token)

      payload, headers = JWT.decode(
        response[:access_token],
        AppArtifacts.store.oidc_primary_public_key,
        true,
        algorithm: 'RS256',
      )
      expect(headers).to include('typ' => 'at+jwt', 'alg' => 'RS256')
      expect(payload).to include(
        'iss' => root_url,
        'sub' => client_id,
        'client_id' => client_id,
        'aud' => audience,
        'scope' => 'records:read',
      )
      expect(payload['exp'] - payload['iat']).to eq(300)
    end

    it 'returns the same token when asked again' do
      expect(form.response[:access_token]).to eq(form.response[:access_token])
    end

    it 'uses the configured token lifetime' do
      allow(IdentityConfig.store).to receive(:client_credentials_token_ttl_seconds).and_return(60)

      expect(form.response[:expires_in]).to eq(60)
    end

    context 'with no scope requested' do
      before { params.delete(:scope) }

      it 'grants every scope the client is registered for' do
        expect(form.response[:scope]).to eq('records:read records:write')
      end
    end

    context 'with a scope the client is not registered for' do
      before { params[:scope] = 'records:read records:delete' }

      it 'is invalid_scope' do
        expect(form.valid?).to eq(false)
        expect(oauth_error).to eq('invalid_scope')
        expect(form.http_status).to eq(:bad_request)
      end
    end

    context 'with a scope that names a person or delegation' do
      let(:allowed_scopes) { %w[records:read email profile token_exchange] }

      before { params[:scope] = 'email' }

      it 'never grants it, even when listed for the client' do
        expect(oauth_error).to eq('invalid_scope')
        expect(service_provider.client_credentials_scopes).to eq(%w[records:read])
      end
    end

    context 'with a malformed scope parameter' do
      before { params[:scope] = ['records:read'] }

      it 'is invalid_scope' do
        expect(oauth_error).to eq('invalid_scope')
      end
    end

    context 'with an audience the client is not registered for' do
      before { params[:audience] = 'https://other.example.gov' }

      it 'is invalid_target' do
        expect(oauth_error).to eq('invalid_target')
      end
    end

    context 'with resource instead of audience' do
      before do
        params.delete(:audience)
        params[:resource] = audience
      end

      it 'is valid' do
        expect(form.valid?).to eq(true)
      end
    end

    context 'with no audience and one registered audience' do
      before { params.delete(:audience) }

      it 'uses the registered audience' do
        payload, = JWT.decode(form.response[:access_token], nil, false)
        expect(payload['aud']).to eq(audience)
      end
    end

    context 'with no audience and several registered audiences' do
      let(:allowed_audiences) { [audience, 'https://other.example.gov'] }

      before { params.delete(:audience) }

      it 'requires the client to name one' do
        expect(oauth_error).to eq('invalid_target')
      end
    end

    context 'with the client_id only in the assertion' do
      before { params.delete(:client_id) }

      it 'is valid' do
        expect(form.valid?).to eq(true)
      end
    end

    context 'when the feature is off' do
      before do
        allow(IdentityConfig.store).to receive(:feature_client_credentials_enabled)
          .and_return(false)
      end

      it 'is unsupported_grant_type' do
        expect(oauth_error).to eq('unsupported_grant_type')
        expect(form.http_status).to eq(:bad_request)
      end
    end

    context 'when the client is not opted in' do
      before { allow(IdentityConfig.store).to receive(:client_credentials_clients).and_return([]) }

      it 'is unauthorized_client' do
        expect(oauth_error).to eq('unauthorized_client')
        expect(form.http_status).to eq(:bad_request)
      end
    end

    context 'when the client is a public PKCE client' do
      let(:service_provider_traits) { { pkce: true, active: true } }

      it 'is unauthorized_client' do
        expect(oauth_error).to eq('unauthorized_client')
      end
    end

    context 'when the client is inactive' do
      let(:service_provider_traits) { { pkce: nil, active: false } }

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
        expect(form.http_status).to eq(:unauthorized)
      end
    end

    context 'when the client is unknown' do
      before do
        params[:client_id] = 'unknown'
        assertion_payload.merge!(iss: 'unknown', sub: 'unknown')
      end

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
        expect(form.http_status).to eq(:unauthorized)
      end
    end

    it 'answers the same for an unknown client and a signature that does not verify' do
      responses = [client_id, 'unknown'].map do |claimed|
        payload = assertion_payload.merge(iss: claimed, sub: claimed)
        client_assertion = JWT.encode(payload, OpenSSL::PKey::RSA.new(2048), 'RS256')
        described_class.new(params.merge(client_id: claimed, client_assertion:)).response
      end

      expect(responses).to all eq(
        error: 'invalid_client', error_description: 'client authentication failed',
      )
    end

    context 'without a client assertion' do
      before { params.delete(:client_assertion) }

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with the wrong client assertion type' do
      before { params[:client_assertion_type] = 'something-else' }

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with an assertion signed by another key' do
      let(:client_private_key) do
        OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp2.key').read)
      end

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with an expired assertion' do
      before do
        assertion_payload.merge!(iat: 10.minutes.ago.to_i, exp: 5.minutes.ago.to_i)
      end

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with an assertion for another audience' do
      before { assertion_payload[:aud] = 'https://example.com/token' }

      it 'is invalid_client' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with an assertion with no jti' do
      before { assertion_payload.delete(:jti) }

      it 'is invalid_client even while the rollout flag is off' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with an assertion with no exp' do
      before { assertion_payload.delete(:exp) }

      it 'is invalid_client even while the rollout flag is off' do
        expect(oauth_error).to eq('invalid_client')
      end
    end

    context 'with a replayed assertion' do
      it 'is invalid_client' do
        expect(described_class.new(params).valid?).to eq(true)

        expect(oauth_error).to eq('invalid_client')
        expect(form.errors.details[:client_assertion].pluck(:type)).to include(:replayed_jti)
      end
    end

    context 'with a client that is not opted in and a bad assertion' do
      before do
        allow(IdentityConfig.store).to receive(:client_credentials_clients).and_return([])
        assertion_payload[:aud] = 'https://example.com/token'
      end

      it 'authenticates the client before saying anything about its registration' do
        expect(oauth_error).to eq('invalid_client')
      end
    end
  end

  describe '#submit' do
    it 'reports the issued token for analytics, with no secret' do
      result = form.submit

      expect(result.success?).to eq(true)
      expect(result.extra).to include(
        client_id:,
        audience:,
        scope: 'records:read',
        requested_scope: 'records:read',
        expires_in: 300,
        oauth_error_code: nil,
        integration_errors: nil,
      )
      expect(result.extra[:jti]).to be_present
      expect(result.extra.values.join(' ')).not_to include(client_assertion)
      expect(result.extra.values.join(' ')).not_to include(form.response[:access_token])
    end

    context 'when refused' do
      before { params[:scope] = 'records:delete' }

      it 'reports the error code' do
        result = form.submit

        expect(result.success?).to eq(false)
        expect(result.extra).to include(oauth_error_code: 'invalid_scope', jti: nil, scope: nil)
        expect(result.extra[:integration_errors]).to include(
          event: :oidc_client_credentials_token_request,
          integration_exists: true,
          request_issuer: client_id,
        )
      end
    end
  end

  describe '#client_id_for_request' do
    it 'prefers the client_id parameter' do
      params[:client_id] = 'a'

      expect(form.client_id_for_request).to eq('a')
    end

    it 'falls back to the unverified assertion issuer' do
      params.delete(:client_id)

      expect(form.client_id_for_request).to eq(client_id)
    end

    it 'is nil for a malformed assertion' do
      params.merge!(client_id: nil, client_assertion: 'x.y')

      expect(form.client_id_for_request).to be_nil
    end
  end
end
