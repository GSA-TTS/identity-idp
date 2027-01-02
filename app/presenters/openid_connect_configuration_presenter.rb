# frozen_string_literal: true

class OpenidConnectConfigurationPresenter
  include Rails.application.routes.url_helpers

  def configuration
    {
      acr_values_supported: Saml::Idp::Constants::VALID_AUTHN_CONTEXTS,
      claims_parameter_supported: false,
      claims_supported: claims_supported,
      # RFC 8414: a server that leaves this out is taken not to support PKCE
      code_challenge_methods_supported: %w[S256],
      grant_types_supported:,
      request_parameter_supported: false,
      # OpenID Connect Discovery 1.0 §3: a server that leaves this out is taken to support
      # request_uri, and one that leaves out response_modes_supported to support fragment.
      request_uri_parameter_supported: false,
      response_modes_supported: %w[query],
      response_types_supported: %w[code],
      scopes_supported: OpenidConnectAttributeScoper::VALID_SCOPES,
      subject_types_supported: %w[pairwise],
    }.merge(url_configuration).merge(crypto_configuration)
  end

  def url_options
    {}
  end

  private

  def url_configuration
    {
      authorization_endpoint: openid_connect_authorize_url,
      issuer: root_url,
      jwks_uri: api_openid_connect_certs_url,
      service_documentation: 'https://developers.login.gov/',
      token_endpoint: api_openid_connect_token_url,
      userinfo_endpoint: api_openid_connect_userinfo_url,
      end_session_endpoint: openid_connect_logout_url,
    }
  end

  def crypto_configuration
    {
      id_token_signing_alg_values_supported: %w[RS256],
      id_token_encryption_alg_values_supported: [OpenidConnect::JweEncryptor::ALG],
      id_token_encryption_enc_values_supported: [OpenidConnect::JweEncryptor::ENC],
      token_endpoint_auth_methods_supported: %w[private_key_jwt],
      token_endpoint_auth_signing_alg_values_supported: %w[RS256],
      userinfo_encryption_alg_values_supported: [OpenidConnect::JweEncryptor::ALG],
      userinfo_encryption_enc_values_supported: [OpenidConnect::JweEncryptor::ENC],
    }
  end

  def grant_types_supported
    grant_types = %w[authorization_code]
    if IdentityConfig.store.feature_client_credentials_enabled
      grant_types << ClientCredentials::Constants::GRANT_TYPE
    end
    grant_types
  end

  def claims_supported
    OpenidConnectAttributeScoper::UNSCOPED_CLAIMS + OpenidConnectAttributeScoper::CLAIMS
  end
end
