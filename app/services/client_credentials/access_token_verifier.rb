# frozen_string_literal: true

module ClientCredentials
  # Checks a machine access token (AccessTokenIssuer) that was presented to an API of Login.gov's
  # own. Other resource servers do the same checks against the published JWKS.
  #
  # Unlike them, this also looks the client up again, so taking a client, a scope or an audience
  # off the list stops its tokens here at once instead of when they expire.
  class AccessTokenVerifier
    include Rails.application.routes.url_helpers

    # @param [String] token
    # @param [String] audience what the token has to be for, and for nothing else
    # @param [String] scope what it has to allow
    # @return [ServiceProvider, nil] the client the token was issued to, when it is good here
    def self.verify(token, audience:, scope:)
      new(token, audience:, scope:).service_provider
    end

    def initialize(token, audience:, scope:)
      @token = token
      @audience = audience
      @scope = scope
    end

    def service_provider
      return if claims.nil? || claims['scope'].to_s.split.exclude?(scope)

      client = ServiceProvider.find_by(issuer: claims['client_id'])
      client if client&.active? && allowed?(client)
    end

    def url_options
      {}
    end

    private

    attr_reader :token, :audience, :scope

    def allowed?(client)
      client.client_credentials_allowed? &&
        client.client_credentials_scopes.include?(scope) &&
        client.client_credentials_audiences.include?(audience)
    end

    def claims
      return @claims if defined?(@claims)

      payload, header = JWT.decode(
        token.to_s,
        nil,
        true,
        algorithm: IdTokenBuilder::JWT_SIGNING_ALGORITHM,
        iss: root_url,
        verify_iss: true,
        required_claims: %w[aud exp client_id],
      ) { |token_header| signing_key(token_header['kid']) }
      @claims = (payload if header['typ'] == Constants::ACCESS_TOKEN_JWT_TYPE &&
                            payload['aud'] == audience)
    rescue JWT::DecodeError
      @claims = nil
    end

    def signing_key(kid)
      Rails.application.config.oidc_public_key_queue.find do |public_key|
        JWT::JWK.new(public_key).kid == kid
      end
    end
  end
end
