# frozen_string_literal: true

# Counts the errors in an app's sign-in requests for a few days, so that the portal can show them
# to the team that runs the app.
#
# An error's message can repeat part of the request. For example, when a client assertion has the
# wrong subject, the message quotes the subject. So nothing from a request is kept: only names from
# the lists below, a count and a time. The message is written from those names when it is read.
class RecentIntegrationErrors
  STEPS = %w[
    oidc_request_authorization
    oidc_token_request
    oidc_bearer_token_auth
    oidc_logout_requested
    oidc_logout_submitted
    saml_auth_request
    saml_logout_request
    saml_remote_logout_request
  ].freeze

  PARAMETERS = %w[
    access_token
    acr_values
    audience
    client_assertion
    client_assertion_type
    client_id
    code
    code_challenge
    code_challenge_method
    code_verifier
    dpop_jkt
    dpop_proof
    grant_type
    id_token_hint
    nonce
    post_logout_redirect_uri
    prompt
    redirect_uri
    requested_token_type
    resource
    response_type
    scope
    state
    subject_token
    subject_token_type
    verified_within
  ].freeze

  # Messages that are already shown for these errors. An error about an unknown app isn't here,
  # because there is no team to show it to.
  TRANSLATED_MESSAGES = {
    'invalid_verified_within_duration' =>
      'openid_connect.authorization.errors.invalid_verified_within_duration',
    'invalid_verified_within_format' =>
      'openid_connect.authorization.errors.invalid_verified_within_format',
    'missing_ial' => 'openid_connect.authorization.errors.missing_ial',
    'no_auth' => 'openid_connect.authorization.errors.no_auth',
    'no_valid_acr_values' => 'openid_connect.authorization.errors.no_valid_acr_values',
    'no_valid_scope' => 'openid_connect.authorization.errors.no_valid_scope',
    'pkce_parameter_pair' => 'openid_connect.authorization.errors.pkce_parameter_pair',
    'prompt_invalid' => 'openid_connect.authorization.errors.prompt_invalid',
    'redirect_uri_invalid' => 'openid_connect.authorization.errors.redirect_uri_invalid',
    'redirect_uri_no_match' => 'openid_connect.authorization.errors.redirect_uri_no_match',
    'unauthorized_scope' => 'openid_connect.authorization.errors.unauthorized_scope',
    'present' => 'openid_connect.logout.errors.id_token_hint_present',
    'expired_code' => 'openid_connect.token.errors.expired_code',
    'invalid_aud' => 'openid_connect.token.errors.invalid_aud',
    'invalid_authentication' => 'openid_connect.token.errors.invalid_authentication',
    'invalid_code' => 'openid_connect.token.errors.invalid_code',
    'invalid_code_verifier' => 'openid_connect.token.errors.invalid_code_verifier',
    'invalid_iat' => 'openid_connect.token.errors.invalid_iat',
    'invalid_signature' => 'openid_connect.token.errors.invalid_signature',
    'malformed_authorization' => 'openid_connect.user_info.errors.malformed_authorization',
  }.freeze

  SAML_TRANSLATED_MESSAGES = {
    'blank_cert_element_req' => 'errors.messages.blank_cert_element_req',
    'both_auth_and_logout_request' => 'errors.messages.both_auth_and_logout_request',
    'invalid_signature' => 'errors.messages.invalid_signature',
    'no_auth_or_logout_request' => 'errors.messages.no_auth_or_logout_request',
    'no_cert_registered' => 'errors.messages.no_cert_registered',
    'no_response_url' => 'errors.messages.no_response_url',
    'unauthorized_authn_context' => 'errors.messages.unauthorized_authn_context',
    'unauthorized_nameid_format' => 'errors.messages.unauthorized_nameid_format',
  }.freeze

  # Errors whose usual message is written for a person filling in a form, or that have none. Only
  # the portal shows these, and it is in English only.
  PLAIN_MESSAGES = {
    'blank' => 'is missing',
    'inclusion' => 'is not one of the accepted values',
    'invalid' => 'is not valid',
    'too_short' => "is too short (minimum is " \
                   "#{OpenidConnectAuthorizeForm::RANDOM_VALUE_MINIMUM_LENGTH} characters)",
    'invalid_exp' => 'has an exp that is too long after its iat',
    'missing_exp' => 'has no exp, or one that is not a number',
    'missing_jti' => 'has no jti, or one that is not text',
    'replayed_jti' => 'has a jti that was already used',
    'no_user_found_from_session_index' => 'No session was found for the SessionIndex.',
  }.freeze

  OTHER = 'other'
  OTHER_MESSAGE = 'Login.gov rejected the request for another reason.'
  TYPES = (
    TRANSLATED_MESSAGES.keys + SAML_TRANSLATED_MESSAGES.keys + PLAIN_MESSAGES.keys
  ).uniq.freeze

  DOCUMENTATION_SENTENCE =
    %r{\s*Please see our documentation at (?<url>https://developers\.login\.gov/\S+)\z}

  class << self
    # @param [String,Symbol] step Where the error happened
    # @param [String,nil] issuer The app that the request named
    # @param [Boolean] integration_exists Whether the issuer is a known app
    # @param [Hash{Symbol=>Hash{Symbol=>true}}] error_details Types of errors for each parameter
    def record(step:, issuer:, integration_exists:, error_details:)
      return unless enabled? && integration_exists && issuer.present? && error_details.present?

      new(issuer).record(step:, error_details:)
    rescue Redis::BaseError, ConnectionPool::TimeoutError => err
      # Someone is trying to sign in, and this is only a count
      NewRelic::Agent.notice_error(err)
    end

    def enabled?
      IdentityConfig.store.recent_integration_errors_enabled
    end

    def days
      IdentityConfig.store.recent_integration_errors_days
    end
  end

  def initialize(issuer)
    @issuer = issuer
  end

  def record(step:, error_details:)
    now = Time.zone.now.utc
    key = key_for(now.to_date)
    names = error_details.flat_map do |parameter, types|
      types.keys.map { |type| stored_name(step, parameter, type) }
    end

    REDIS_THROTTLE_POOL.with do |client|
      client.multi do |multi|
        names.uniq.each do |name|
          multi.hincrby(key, "#{name}/count", 1)
          multi.hset(key, "#{name}/last_seen_at", now.to_i)
        end
        multi.expire(key, self.class.days.days.to_i)
      end
    end
  end

  # @return [Array<Hash>] most recent first
  def all
    totals = Hash.new { |hash, name| hash[name] = { 'count' => 0, 'last_seen_at' => 0 } }

    stored_days.each do |fields|
      fields.each do |field, value|
        name, _slash, measure = field.rpartition('/')
        total = totals[name]
        total[measure] =
          measure == 'count' ? total[measure] + value.to_i : [total[measure], value.to_i].max
      end
    end

    totals.map { |name, total| describe(name, total) }.sort_by { |error| error[:last_seen_at] }
      .reverse
  end

  private

  attr_reader :issuer

  def stored_days
    today = Time.zone.now.utc.to_date
    REDIS_THROTTLE_POOL.with do |client|
      client.pipelined do |pipeline|
        self.class.days.times { |days_ago| pipeline.hgetall(key_for(today - days_ago)) }
      end
    end
  end

  def key_for(date)
    "recent-integration-errors:#{Digest::SHA256.hexdigest(issuer)}:#{date.iso8601}"
  end

  # Anything that isn't in a list is stored as "other", in case it came from the request
  def stored_name(step, parameter, type)
    [[step, STEPS], [parameter, PARAMETERS], [type, TYPES]].map do |value, known|
      known.include?(value.to_s) ? value.to_s : OTHER
    end.join('/')
  end

  def describe(name, total)
    step, parameter, type = name.split('/')
    message = message_for(step, type)
    documentation = message.match(DOCUMENTATION_SENTENCE)

    {
      step:,
      parameter: (parameter if parameter != OTHER),
      type:,
      message: documentation ? documentation.pre_match : message,
      documentation_url: documentation && documentation[:url],
      count: total['count'],
      last_seen_at: Time.zone.at(total['last_seen_at']).utc.iso8601,
    }
  end

  def message_for(step, type)
    translations = step.start_with?('saml') ? SAML_TRANSLATED_MESSAGES : TRANSLATED_MESSAGES
    return PLAIN_MESSAGES.fetch(type, OTHER_MESSAGE) if !translations.key?(type)

    I18n.t(
      translations[type],
      locale: :en,
      count: OpenidConnectAuthorizeForm::MINIMUM_REPROOF_VERIFIED_WITHIN_DAYS,
      url: Rails.application.routes.url_helpers.api_openid_connect_token_url,
    )
  end
end
