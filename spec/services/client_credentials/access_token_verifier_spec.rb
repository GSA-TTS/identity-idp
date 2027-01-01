require 'rails_helper'

RSpec.describe ClientCredentials::AccessTokenVerifier do
  include Rails.application.routes.url_helpers

  let(:client_id) { 'urn:gov:example:machine' }
  let(:audience) { 'https://idp.example.gov/api/agency' }
  let(:scopes) { ['forms'] }
  let(:now) { Time.zone.now }
  let(:token) do
    ClientCredentials::AccessTokenIssuer.issue(client_id:, audience:, scopes:, now:).token
  end
  let(:clients) do
    [{ 'issuer' => client_id, 'scopes' => ['forms'], 'audiences' => [audience] }]
  end
  let!(:service_provider) do
    create(:service_provider, :active, issuer: client_id, certs: ['saml_test_sp'], pkce: nil)
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      feature_client_credentials_enabled: true, client_credentials_clients: clients,
    )
  end

  subject(:client) { described_class.verify(token, audience:, scope: 'forms') }

  it 'is the client the token was issued to' do
    expect(client).to eq(service_provider)
  end

  context 'with a token for another resource server' do
    let(:token) do
      ClientCredentials::AccessTokenIssuer.issue(
        client_id:, audience: 'https://api.example.gov', scopes:,
      ).token
    end

    it { is_expected.to be_nil }
  end

  context 'without the scope' do
    let(:scopes) { ['records:read'] }

    it { is_expected.to be_nil }
  end

  context 'once it has expired' do
    let(:now) { 10.minutes.ago }

    it { is_expected.to be_nil }
  end

  context 'when the client, its scope or its audience has since been taken off the list' do
    it 'stops at once' do
      token
      [
        [],
        [clients.first.merge('scopes' => ['records:read'])],
        [clients.first.merge('audiences' => ['https://api.example.gov'])],
      ].each do |now_allowed|
        allow(IdentityConfig.store).to receive(:client_credentials_clients).and_return(now_allowed)
        expect(described_class.verify(token, audience:, scope: 'forms')).to be_nil
      end
    end
  end

  context 'when the client is not active' do
    before { service_provider.update!(active: false) }

    it { is_expected.to be_nil }
  end

  context 'with anything else Login.gov or someone else signed' do
    let(:claims) do
      {
        iss: root_url(locale: nil),
        aud: audience,
        scope: 'forms',
        client_id:,
        sub: client_id,
        exp: 5.minutes.from_now.to_i,
      }
    end
    let(:key) { AppArtifacts.store.oidc_primary_private_key }
    let(:kid) { JWT::JWK.new(key).kid }

    def verify(token)
      described_class.verify(token, audience:, scope: 'forms')
    end

    # Made by hand, because the gem won't use a public key as an HMAC secret.
    def signed_with_the_public_key
      input = [{ alg: 'HS256', typ: 'at+jwt', kid: }, claims].map do |part|
        Base64.urlsafe_encode64(part.to_json, padding: false)
      end.join('.')
      signature = OpenSSL::HMAC.digest('SHA256', key.public_to_pem, input)
      "#{input}.#{Base64.urlsafe_encode64(signature, padding: false)}"
    end

    it 'only takes an access token from the IdP’s own key' do
      stranger = OpenSSL::PKey::RSA.new(2048)

      expect(verify(JWT.encode(claims, key, 'RS256', typ: 'at+jwt', kid:))).to eq(service_provider)
      expect(verify(JWT.encode(claims, key, 'RS256', typ: 'JWT', kid:))).to be_nil
      expect(verify(JWT.encode(claims, key, 'RS256', typ: 'at+jwt'))).to be_nil
      expect(verify(JWT.encode(claims, stranger, 'RS256', typ: 'at+jwt', kid:))).to be_nil
      expect(verify(JWT.encode(claims, nil, 'none', typ: 'at+jwt', kid:))).to be_nil
      expect(verify(signed_with_the_public_key)).to be_nil
      expect(verify(JWT.encode(claims.except(:exp), key, 'RS256', typ: 'at+jwt', kid:))).to be_nil
      [
        { aud: [audience] },
        { aud: [audience, 'https://api.example.gov'] },
        { iss: 'https://other.example.gov/' },
        { nbf: 5.minutes.from_now.to_i },
        { client_id: 'urn:gov:example:unknown' },
      ].each do |change|
        changed = JWT.encode(claims.merge(change), key, 'RS256', typ: 'at+jwt', kid:)
        expect(verify(changed)).to be_nil, change.inspect
      end
      expect(verify(nil)).to be_nil
      expect(verify('a.b.c')).to be_nil
    end
  end
end
