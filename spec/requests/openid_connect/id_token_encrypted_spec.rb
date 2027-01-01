require 'rails_helper'

RSpec.describe 'OpenID Connect encrypted ID tokens' do
  let(:certs) { ['saml_test_sp'] }
  let(:service_provider) { create(:service_provider, ial: 2, certs:) }
  let(:allowed_issuers) { [service_provider.issuer] }
  let(:user) { create(:user) }
  let(:nonce) { SecureRandom.hex }
  let(:code_verifier) { SecureRandom.hex }
  let(:identity) do
    IdentityLinker.new(user, service_provider).link_identity(
      acr_values: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
      nonce:,
      rails_session_id: SecureRandom.hex,
      ial: 1,
      code_challenge: Digest::SHA256.urlsafe_base64digest(code_verifier),
      scope: 'openid email',
    )
  end
  let(:private_key) { OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp.key').read) }
  let(:other_private_key) do
    OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp2.key').read)
  end
  let(:server_public_key) { Rails.application.config.oidc_public_key }

  before do
    allow(IdentityConfig.store).to receive(:id_token_encryption_allowed_issuers)
      .and_return(allowed_issuers)
    OutOfBandSessionAccessor.new(identity.rails_session_id).put_empty_user_session(300)
  end

  def redeem_code
    post api_openid_connect_token_path, params: {
      grant_type: 'authorization_code',
      code: identity.session_uuid,
      code_verifier:,
    }
  end

  def id_token
    JSON.parse(response.body)['id_token']
  end

  def jwe_header(compact_jwe)
    JSON.parse(Base64.urlsafe_decode64(compact_jwe.split('.').first))
  end

  def verify(jws)
    JWT.decode(
      jws, server_public_key, true,
      algorithm: 'RS256', iss: root_url, verify_iss: true,
      aud: service_provider.issuer, verify_aud: true
    )
  end

  # In a request spec there is no controller instance until the request has run, so the
  # controller-spec `stub_analytics` has nothing to stub; stub every controller instead.
  def stub_request_analytics
    @analytics = FakeAnalytics.new
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(@analytics)
  end

  describe 'a service provider on the list' do
    it 'receives the ID token as one compact JWE with nothing in the clear' do
      redeem_code

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body).to include('access_token' => identity.access_token, 'token_type' => 'Bearer')
      expect(id_token.split('.').length).to eq(5)
      expect(response.body).not_to include(user.email_addresses.first.email)
      expect(response.body).not_to include(identity.uuid)
    end

    it 'names the registered key and marks the payload as a nested JWT' do
      redeem_code

      expect(jwe_header(id_token)).to eq(
        'alg' => 'RSA-OAEP',
        'enc' => 'A256GCM',
        'zip' => 'DEF',
        'typ' => 'JWT',
        'cty' => 'JWT',
        'kid' => JWT::JWK.new(private_key.public_key).kid,
      )
    end

    it 'decrypts to a JWS signed by Login.gov with exactly the claims of the plain token' do
      freeze_time do
        plain_payload = verify(
          IdTokenBuilder.new(identity: identity.reload, code: identity.session_uuid)
            .send(:signed_id_token),
        ).first
        redeem_code

        jws = JWE.decrypt(id_token, private_key)
        payload, header = verify(jws)

        expect(header).to include(
          'alg' => 'RS256',
          'kid' => JWT::JWK.new(AppArtifacts.store.oidc_primary_private_key).kid,
        )
        expect(payload.except('jti')).to eq(plain_payload.except('jti'))
        expect(payload).to include(
          'sub' => identity.uuid,
          'nonce' => nonce,
          'email' => user.email_addresses.first.email,
        )
      end
    end

    it 'cannot be decrypted with another key' do
      redeem_code

      expect { JWE.decrypt(id_token, other_private_key) }
        .to raise_error(OpenSSL::PKey::RSAError)
    end
  end

  describe 'a service provider not on the list' do
    let(:allowed_issuers) { ['some-other-issuer'] }

    it 'receives the signed ID token exactly as before' do
      redeem_code

      expect(response).to have_http_status(:ok)
      expect(id_token.split('.').length).to eq(3)
      payload, header = verify(id_token)
      expect(header.keys).to match_array(%w[alg kid])
      expect(payload).to include('sub' => identity.uuid, 'nonce' => nonce)
    end
  end

  describe 'a listed service provider without a usable key' do
    shared_examples 'a refused request that releases nothing' do
      it 'answers 500 server_error with no token and logs the failure' do
        stub_request_analytics
        redeem_code

        expect(response).to have_http_status(:internal_server_error)
        expect(JSON.parse(response.body)).to eq(
          'error' => 'server_error',
          'error_description' => t('openid_connect.token.errors.id_token_encryption_unavailable'),
        )
        expect(response.body).not_to include(user.email_addresses.first.email)
        expect(response.body).not_to include(identity.uuid)
        expect(response.body).not_to include(identity.access_token)
        expect(@analytics).to have_logged_event(
          :openid_connect_id_token_encryption_failed,
          client_id: service_provider.issuer,
          error: 'OpenidConnect::JweEncryptor::NoUsableKeyError',
        )
      end
    end

    context 'with no registered certificate' do
      let(:certs) { [] }

      include_examples 'a refused request that releases nothing'
    end

    context 'with a certificate name that does not exist' do
      let(:certs) { ['i_do_not_exist'] }

      include_examples 'a refused request that releases nothing'
    end
  end

  describe 'discovery' do
    it 'advertises the ID token encryption algorithms' do
      get openid_connect_configuration_path

      config = JSON.parse(response.body)
      expect(config['id_token_encryption_alg_values_supported']).to eq(%w[RSA-OAEP])
      expect(config['id_token_encryption_enc_values_supported']).to eq(%w[A256GCM])
    end
  end
end
