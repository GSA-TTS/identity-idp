require 'rails_helper'

RSpec.describe OpenidConnectConfigurationPresenter do
  include Rails.application.routes.url_helpers

  subject(:presenter) { OpenidConnectConfigurationPresenter.new }

  describe '#configuration' do
    subject(:configuration) { presenter.configuration }

    before do
      allow(IdentityConfig.store).to receive(:token_exchange_enabled).and_return(false)
      allow(IdentityConfig.store).to receive(:feature_client_credentials_enabled).and_return(false)
    end

    it 'includes information about the OpenID Connect integration' do
      aggregate_failures do
        expect(configuration[:issuer]).to eq(root_url)
        expect(configuration[:authorization_endpoint]).to eq(openid_connect_authorize_url)
        expect(configuration[:token_endpoint]).to eq(api_openid_connect_token_url)
        expect(configuration[:userinfo_endpoint]).to eq(api_openid_connect_userinfo_url)
        expect(configuration[:end_session_endpoint]).to eq(openid_connect_logout_url)
        expect(configuration[:jwks_uri]).to eq(api_openid_connect_certs_url)
        expect(configuration[:service_documentation]).to eq('https://developers.login.gov/')
        expect(configuration[:response_types_supported]).to eq(%w[code])
        expect(configuration[:response_modes_supported]).to eq(%w[query])
        expect(configuration[:request_uri_parameter_supported]).to eq(false)
        expect(configuration[:request_parameter_supported]).to eq(false)
        expect(configuration[:claims_parameter_supported]).to eq(false)
        expect(configuration[:grant_types_supported]).to eq(%w[authorization_code])
        expect(configuration[:code_challenge_methods_supported]).to eq(%w[S256])
        expect(configuration[:acr_values_supported])
          .to match_array(Saml::Idp::Constants::VALID_AUTHN_CONTEXTS)
        expect(configuration[:subject_types_supported]).to eq(%w[pairwise])
        expect(configuration[:id_token_signing_alg_values_supported]).to eq(%w[RS256])
        expect(configuration[:token_endpoint_auth_methods_supported]).to eq(%w[private_key_jwt])
        expect(configuration[:token_endpoint_auth_signing_alg_values_supported]).to eq(%w[RS256])
        expect(configuration[:id_token_encryption_alg_values_supported]).to eq(%w[RSA-OAEP])
        expect(configuration[:id_token_encryption_enc_values_supported]).to eq(%w[A256GCM])
        expect(configuration[:userinfo_encryption_alg_values_supported]).to eq(%w[RSA-OAEP])
        expect(configuration[:userinfo_encryption_enc_values_supported]).to eq(%w[A256GCM])
        expect(configuration[:scopes_supported]).to_not include(TokenExchange::Constants::SCOPE)

        claims = OpenidConnectAttributeScoper::UNSCOPED_CLAIMS +
                 OpenidConnectAttributeScoper::CLAIMS
        expect(configuration[:claims_supported]).to match_array(claims)
      end
    end

    context 'with the client_credentials pilot enabled' do
      before do
        allow(IdentityConfig.store).to receive(:feature_client_credentials_enabled)
          .and_return(true)
      end

      it 'advertises the client_credentials grant' do
        expect(configuration[:grant_types_supported])
          .to eq(%w[authorization_code client_credentials])
      end
    end
  end
end
