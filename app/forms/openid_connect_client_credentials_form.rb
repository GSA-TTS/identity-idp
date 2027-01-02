# frozen_string_literal: true

# The client_credentials grant (RFC 6749 §4.4) for a machine client: an agency's automated system
# authenticates as itself with a private key JWT (RFC 7523) and gets a short-lived access token
# for one resource server, with the scopes it is registered for.
#
# No person is involved. The request carries no code, no session and no subject token, and this
# form never reads, changes or acts as a user; the token it issues names the client.
class OpenidConnectClientCredentialsForm
  include ActiveModel::Model

  ATTRS = %i[
    grant_type
    client_id
    client_assertion
    client_assertion_type
    scope
    audience
    resource
    token_url
  ].freeze

  attr_reader(*ATTRS)

  # Ordered cheapest first; each check is skipped once an earlier one has failed, so a request is
  # authenticated before it learns anything about what the client is registered for.
  validate :validate_grant_type
  validate :validate_client_present, unless: :rejected?
  validate :validate_client_assertion, unless: :rejected?
  validate :validate_rate_limit, unless: :rejected?
  validate :validate_client_allowed, unless: :rejected?
  validate :validate_audience, unless: :rejected?
  validate :validate_scope, unless: :rejected?

  def initialize(params)
    ATTRS.each do |key|
      instance_variable_set(:"@#{key}", params[key])
    end
  end

  # The assertion validator records the assertion's `jti` as used and an issued token is not
  # stored, so the result is memoized: the controller asks more than once per request.
  def valid?
    return @valid if defined?(@valid)

    @valid = super
  end

  def submit
    success = valid?
    FormResponse.new(success:, errors:, extra: extra_analytics_attributes)
  end

  def response
    return error_response unless valid?

    {
      access_token: issued_token.token,
      token_type: 'Bearer',
      expires_in: issued_token.expires_in,
      scope: issued_token.scope,
    }
  end

  # RFC 6749 §5.2: client authentication failed is a 401; every other error is a 400, apart from
  # too many requests.
  def http_status
    return :ok if valid?
    return :too_many_requests if rate_limited?

    oauth_error == 'invalid_client' ? :unauthorized : :bad_request
  end

  # The client a request claims to be: the `client_id` parameter, or else the unverified `iss` of
  # the client assertion (RFC 7523 §3 lets a client omit `client_id`). The assertion is still
  # verified against this client's keys.
  # @return [String, nil]
  def client_id_for_request
    return @client_id_for_request if defined?(@client_id_for_request)

    @client_id_for_request = client_id.is_a?(String) && client_id.presence || assertion_issuer
  end

  private

  def rejected?
    errors.any?
  end

  def assertion_issuer
    return unless client_assertion.is_a?(String) && client_assertion.present?

    payload, _headers = JWT.decode(client_assertion, nil, false)
    payload['iss'] if payload.is_a?(Hash) && payload['iss'].is_a?(String)
  rescue JWT::DecodeError
    nil
  end

  def validate_grant_type
    return if IdentityConfig.store.feature_client_credentials_enabled &&
              grant_type == ClientCredentials::Constants::GRANT_TYPE

    errors.add(:grant_type, :unsupported_grant_type, message: 'unsupported grant_type')
  end

  # An unknown or inactive client gets the same answer as a bad assertion, so the endpoint does
  # not say which issuers exist.
  def validate_client_present
    unless client_assertion_type == ClientCredentials::Constants::CLIENT_ASSERTION_TYPE &&
           client_assertion.is_a?(String) && client_assertion.present?
      errors.add(
        :client_assertion, :missing_client_assertion,
        message: 'a private_key_jwt client_assertion is required'
      )
      return
    end

    return if service_provider&.active?

    errors.add(:client_id, :unknown_client, message: 'client authentication failed')
  end

  # Always requires `exp` and a single-use `jti`, whatever the rollout flag for existing
  # integrations says: this grant is new, so no client depends on the older behavior.
  def validate_client_assertion
    validator = OpenidConnectClientAssertionValidator.new(
      client_assertion:,
      client_id: client_id_for_request,
      service_provider:,
      audience_url: token_url,
      require_exp_and_jti: true,
    )
    validator.errors.each do |error|
      errors.add(error.attribute, error.message, type: error.type)
    end
  end

  # A well-behaved client reuses its token until it nears expiry, so a high rate is a fault or a
  # misuse. Only requests that the client signed count, so nobody else can use up its limit. The
  # limit for each IP address in Rack::Attack covers the rest.
  def validate_rate_limit
    rate_limiter.attempt! { nil }
  rescue RedisRateLimiter::LimitError
    errors.add(:client_id, :rate_limited, message: 'has made too many token requests')
  end

  def rate_limited?
    errors.of_kind?(:client_id, :rate_limited)
  end

  def rate_limiter
    RedisRateLimiter.new(
      key: "client-credentials:#{Digest::SHA256.hexdigest(client_id_for_request)}",
      max_requests: IdentityConfig.store.client_credentials_requests_per_client_id_limit,
      interval: IdentityConfig.store.client_credentials_requests_per_client_id_period,
    )
  end

  def validate_client_allowed
    return if service_provider.client_credentials_allowed?

    errors.add(
      :client_id, :unauthorized_client,
      message: 'client is not authorized for the client_credentials grant'
    )
  end

  def validate_audience
    if audience.present? && resource.present? && audience != resource
      errors.add(:audience, :conflicting_audience, message: 'audience and resource differ')
      return
    end

    return if requested_audience.present? && allowed_audiences.include?(requested_audience)

    errors.add(:audience, :invalid_target, message: 'audience is not allowed for this client')
  end

  def validate_scope
    if !scope.nil? && !scope.is_a?(String)
      errors.add(:scope, :invalid_scope, message: 'scope is malformed')
      return
    end

    if granted_scopes.empty?
      errors.add(:scope, :invalid_scope, message: 'no scope requested')
      return
    end

    return if (requested_scopes - allowed_scopes).empty?

    errors.add(:scope, :invalid_scope, message: 'scope is not allowed for this client')
  end

  # With no `audience` (or `resource`), a client registered for exactly one audience gets that
  # one; a client registered for several must name it, so a token is only ever good at one
  # resource server.
  def requested_audience
    requested = audience.presence || resource.presence
    return requested if requested.is_a?(String)
    return allowed_audiences.first if requested.nil? && allowed_audiences.one?
  end

  # RFC 6749 §3.3: with no `scope`, the client gets the scopes it is registered for.
  def requested_scopes
    return allowed_scopes if scope.blank?

    scope.split(' ').compact_blank.uniq
  end

  def granted_scopes
    requested_scopes & allowed_scopes
  end

  def allowed_scopes
    service_provider&.client_credentials_scopes || []
  end

  def allowed_audiences
    service_provider&.client_credentials_audiences || []
  end

  def service_provider
    return @service_provider if defined?(@service_provider)
    return @service_provider = nil if client_id_for_request.blank?

    @service_provider = ServiceProvider.find_by(issuer: client_id_for_request)
  end

  def issued_token
    @issued_token ||= ClientCredentials::AccessTokenIssuer.issue(
      client_id: client_id_for_request,
      audience: requested_audience,
      scopes: granted_scopes,
    )
  end

  def error_response
    { error: oauth_error, error_description: }
  end

  # The same words whether the client doesn't exist or its signature doesn't verify, so the answer
  # doesn't say which clients exist. The log keeps the real reason.
  def error_description
    unauthenticated = errors.any? do |error|
      [error.type, error.options[:type]].intersect?(%i[unknown_client invalid_signature])
    end
    unauthenticated ? 'client authentication failed' : errors.full_messages.join(' ')
  end

  # RFC 6749 §5.2, and RFC 8707 §2 for a resource server the client may not name.
  def oauth_error
    return 'unsupported_grant_type' if errors.include?(:grant_type)
    return 'invalid_client' if errors.include?(:client_assertion)
    return 'temporarily_unavailable' if rate_limited?
    return 'unauthorized_client' if errors.of_kind?(:client_id, :unauthorized_client)
    return 'invalid_client' if errors.include?(:client_id)
    return 'invalid_target' if errors.include?(:audience)

    'invalid_scope'
  end

  def extra_analytics_attributes
    {
      client_id: client_id_for_request,
      audience: (requested_audience if valid?),
      scope: (granted_scopes.join(' ') if valid?),
      requested_scope: scope.presence,
      jti: (issued_token.jti if valid?),
      expires_in: (issued_token.expires_in if valid?),
      oauth_error_code: (oauth_error unless valid?),
      integration_errors:,
    }
  end

  def integration_errors
    return nil if valid? || errors.include?(:grant_type)

    {
      error_details: errors.full_messages,
      error_types: errors.attribute_names,
      event: :oidc_client_credentials_token_request,
      integration_exists: service_provider.present?,
      request_issuer: client_id_for_request,
    }
  end
end
