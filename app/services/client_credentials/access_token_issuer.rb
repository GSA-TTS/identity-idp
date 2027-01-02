# frozen_string_literal: true

module ClientCredentials
  # Issues the access token a machine client gets with the client_credentials grant (RFC 6749
  # §4.4): a JWT access token in the RFC 9068 shape, signed with the same key as ID tokens so a
  # resource server can verify it offline against the published JWKS.
  #
  # The token names a client, never a person. Its `sub` is the client's own identifier, it carries
  # no user claims, and nothing here reads or writes a user, an identity or a session. It is not
  # stored: it is verified by its signature and stops working when it expires.
  class AccessTokenIssuer
    include Rails.application.routes.url_helpers

    IssuedToken = Struct.new(:token, :jti, :expires_in, :scope, :audience, keyword_init: true)

    def self.issue(client_id:, audience:, scopes:, now: Time.zone.now)
      new(client_id:, audience:, scopes:, now:).issue
    end

    def initialize(client_id:, audience:, scopes:, now:)
      @client_id = client_id
      @audience = audience
      @scopes = scopes
      @now = now
    end

    def issue
      expires_in = IdentityConfig.store.client_credentials_token_ttl_seconds
      jti = SecureRandom.uuid
      scope = scopes.join(' ')

      token = JWT.encode(
        payload(jti:, scope:, expires_in:),
        private_key,
        IdTokenBuilder::JWT_SIGNING_ALGORITHM,
        typ: ClientCredentials::Constants::ACCESS_TOKEN_JWT_TYPE,
        kid: JWT::JWK.new(private_key).kid,
      )

      IssuedToken.new(token:, jti:, expires_in:, scope:, audience:)
    end

    def url_options
      {}
    end

    private

    attr_reader :client_id, :audience, :scopes, :now

    # RFC 9068 §2.2. `iss` is the issuer identifier published in discovery, which RFC 9068 §4
    # requires the resource server to match.
    def payload(jti:, scope:, expires_in:)
      issued_at = now.to_i

      {
        iss: root_url,
        sub: client_id,
        client_id:,
        aud: audience,
        scope:,
        iat: issued_at,
        nbf: issued_at,
        exp: issued_at + expires_in,
        jti:,
      }
    end

    def private_key
      AppArtifacts.store.oidc_primary_private_key
    end
  end
end
