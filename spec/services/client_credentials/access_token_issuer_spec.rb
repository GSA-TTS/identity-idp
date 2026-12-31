require 'rails_helper'

RSpec.describe ClientCredentials::AccessTokenIssuer do
  include Rails.application.routes.url_helpers

  describe '.issue' do
    subject(:issued) do
      described_class.issue(client_id:, audience:, scopes: %w[records:read records:write], now:)
    end

    let(:client_id) { 'machine-client' }
    let(:audience) { 'https://api.example.gov' }
    let(:now) { Time.zone.at(1_800_000_000) }

    let(:decoded) do
      travel_to(now) do
        JWT.decode(
          issued.token, AppArtifacts.store.oidc_primary_public_key, true, algorithm: 'RS256'
        )
      end
    end

    it 'signs an RFC 9068 access token for the client with the IdP key' do
      payload, headers = decoded

      expect(headers).to include(
        'alg' => 'RS256',
        'typ' => 'at+jwt',
        'kid' => JWT::JWK.new(AppArtifacts.store.oidc_primary_private_key).kid,
      )
      expect(payload).to eq(
        'iss' => root_url,
        'sub' => client_id,
        'client_id' => client_id,
        'aud' => audience,
        'scope' => 'records:read records:write',
        'iat' => now.to_i,
        'nbf' => now.to_i,
        'exp' => now.to_i + 300,
        'jti' => issued.jti,
      )
    end

    it 'returns the token details' do
      expect(issued).to have_attributes(
        expires_in: 300,
        scope: 'records:read records:write',
        audience:,
      )
    end

    it 'gives each token its own jti' do
      other = described_class.issue(client_id:, audience:, scopes: %w[records:read], now:)

      expect(other.jti).not_to eq(issued.jti)
    end

    it 'uses the configured lifetime' do
      allow(IdentityConfig.store).to receive(:client_credentials_token_ttl_seconds).and_return(60)

      payload, = decoded
      expect(payload['exp'] - payload['iat']).to eq(60)
    end
  end
end
