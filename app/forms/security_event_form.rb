# frozen_string_literal: true

# Handles SET events (Security Event Tokens)
class SecurityEventForm
  include ActionView::Helpers::TranslationHelper
  include ActiveModel::Model
  include Rails.application.routes.url_helpers

  # From https://tools.ietf.org/html/draft-ietf-secevent-http-push-00#section-2.3
  module ErrorCodes
    DUP = 'dup'
    JWS = 'jws'
    JWT_AUD = 'jwtAud'
    JWT_CRYPTO = 'jwtCrypto'
    JWT_HDR = 'jwtHdr'
    JWT_PARSE = 'jwtParse'
    SET_DATA = 'setData'
    SET_TYPE = 'setType'
  end

  # How far ahead of our clock a name change's occurred_at may be. Changes are ordered by it.
  NAME_UPDATE_CLOCK_SKEW = 5.minutes.freeze

  validate :validate_iss
  validate :validate_aud
  validate :validate_event_type
  validate :validate_name_update
  validate :validate_subject_type
  validate :validate_sub
  validate :validate_typ
  validate :validate_exp
  validate :validate_jti
  validate :validate_jwt

  def initialize(body:)
    @body = body
    @jwt_payload, @jwt_headers = parse_jwt
  end

  def submit
    success = valid?

    if success
      SecurityEvent.transaction do
        security_event = SecurityEvent.new(
          event_type: event_type,
          issuer: service_provider.issuer,
          jti: jti,
          user: user,
          occurred_at: occurred_at,
        )
        hold_name_update(security_event) if name_update?
        security_event.save!
      end

      if event_type == SecurityEvent::AUTHORIZATION_FRAUD_DETECTED &&
         IdentityConfig.store.reset_password_on_auth_fraud_event
        ResetUserPassword.new(user: user).call
      end
    end

    FormResponse.new(success: success, errors: errors, extra: extra_analytics_attributes)
  end

  def error_code
    return if valid?

    @error_code ||= ErrorCodes::SET_DATA
  end

  def description
    return if valid?

    errors.full_messages.join(', ')
  end

  def url_options
    {}
  end

  private

  attr_reader :body, :jwt_payload, :jwt_headers

  # @return [Array(Hash, Hash)] parses JWT into [payload, headers]
  def parse_jwt
    payload, headers = JWT.decode(
      body, nil, false, algorithm: 'RS256', leeway: Float::INFINITY
    )
    raise JWT::DecodeError, 'payload is not an object' if !payload.is_a?(Hash)
    [payload, headers]
  rescue JWT::DecodeError
    @error_code = ErrorCodes::JWT_PARSE
    [{}, {}]
  end

  def check_jwt_parse_error
    return false if @error_code != ErrorCodes::JWT_PARSE

    errors.add(
      :jwt, t('risc.security_event.errors.jwt_could_not_parse'),
      type: :jwt_could_not_parse
    )
    true
  end

  def check_public_key_error(public_key)
    return false if public_key.present?

    errors.add(:jwt, t('risc.security_event.errors.no_public_key'), type: :no_public_key)
    @error_code = ErrorCodes::JWS
    true
  end

  def validate_jwt
    return if check_jwt_parse_error

    error_code = nil
    error_message = nil
    error_reason = nil

    matching_public_key = service_provider&.ssl_certs&.find do |ssl_cert|
      error_code = nil
      error_message = nil
      error_reason = nil
      JWT.decode(body, ssl_cert.public_key, true, algorithm: 'RS256', leeway: Float::INFINITY)
    rescue JWT::IncorrectAlgorithm
      error_code = ErrorCodes::JWT_CRYPTO
      error_message = t('risc.security_event.errors.alg_unsupported', expected_alg: 'RS256')
      error_reason = :incorrect_algorithm
      nil
    rescue JWT::VerificationError => err
      error_code = ErrorCodes::JWS
      error_message = err.message
      error_reason = :verification_failed
      nil
    end

    if error_code && error_message && error_reason
      @error_code = error_code
      errors.add(:jwt, error_message, type: error_reason)
    else
      check_public_key_error(matching_public_key)
    end
  end

  def validate_jti
    if jti.blank?
      errors.add(:jti, t('risc.security_event.errors.jti_required'), type: :jti_required)
      return
    end

    return if !user || !service_provider

    return unless record_already_exists?

    errors.add(:jti, t('risc.security_event.errors.jti_not_unique'), type: :jti_not_unique)
    @error_code = ErrorCodes::DUP
  end

  # Memoize this because validations get reset every time valid? is called
  def record_already_exists?
    return @record_already_exists if defined?(@record_already_exists)

    @record_already_exists = SecurityEvent.exists?(
      issuer: service_provider.issuer,
      jti: jti,
      user_id: user.id,
    )
  end

  def validate_iss
    errors.add(:iss, 'invalid issuer', type: :invalid_issuer) if service_provider.blank?
  end

  def validate_aud
    return if jwt_payload.blank?
    return if jwt_payload['aud'] == api_risc_security_events_url

    errors.add(
      :aud,
      t('risc.security_event.errors.aud_invalid', url: api_risc_security_events_url),
      type: :aud_invalid,
    )
    @error_code = ErrorCodes::JWT_AUD
  end

  def validate_event_type
    if event_type.blank?
      errors.add(
        :event_type, t('risc.security_event.errors.event_type_missing'),
        type: :event_type_missing
      )
    elsif !SecurityEvent::EVENT_TYPES.include?(event_type) ||
          (name_update? && !IdentityConfig.store.name_update_from_agency_enabled)
      errors.add(
        :event_type,
        t('risc.security_event.errors.event_type_unsupported', event_type: event_type),
        type: :event_type_unsupported,
      )
      @error_code = ErrorCodes::SET_TYPE
    end
  end

  # Name of record changes carry PII, so only allowed issuers may send them, and the error
  # messages never echo the payload.
  def validate_name_update
    return unless name_update? && IdentityConfig.store.name_update_from_agency_enabled

    if !IdentityConfig.store.name_update_allowed_issuers.include?(client_id)
      errors.add(
        :event_type,
        t('risc.security_event.errors.event_type_not_allowed', event_type: event_type),
        type: :event_type_not_allowed,
      )
      @error_code = ErrorCodes::SET_TYPE
    elsif !valid_name_update_payload?
      errors.add(
        :event, t('risc.security_event.errors.name_update_invalid'),
        type: :name_update_invalid
      )
    end
  end

  def valid_name_update_payload?
    names = [%w[new_name first], %w[new_name last], %w[prior_name first], %w[prior_name last]]
    names.all? { |path| event.dig(*path).is_a?(String) && event.dig(*path).strip.present? } &&
      occurred_at.present? && occurred_at <= NAME_UPDATE_CLOCK_SKEW.from_now &&
      name_update_dob.present?
  rescue TypeError
    false
  end

  def name_update_dob
    Date.iso8601(event['dob'].to_s)
  rescue Date::Error
    nil
  end

  def name_update?
    event_type == SecurityEvent::NAME_OF_RECORD_CHANGED
  end

  # Holds the new name on the event until the user confirms it. A newer pending change wins, so
  # out-of-order delivery can't roll a name back. When two changes follow each other (SMITH to
  # JONES, then JONES to LEE), the kept one takes the prior name of the first, so it still matches
  # the verified profile. A suffix is accepted but not kept: verified PII has no suffix attribute.
  def hold_name_update(security_event)
    pending = SecurityEvent.pending_name_updates.where(user:)
    current = pending.order(occurred_at: :desc).first
    @name_update_superseded = current.present? && current.occurred_at > occurred_at
    if @name_update_superseded
      carry_prior_name_back(current)
      return
    end

    prior = { first_name: event.dig('prior_name', 'first').squish,
              last_name: event.dig('prior_name', 'last').squish }
    current_payload = current && payload_of(current)
    prior = prior_name_of(current_payload) if follows?(current_payload, prior, current_payload)
    pending.update_all(encrypted_payload: nil) # rubocop:disable Rails/SkipsModelValidations
    middle_name = event.dig('new_name', 'middle')
    security_event.name_payload = {
      first_name: event.dig('new_name', 'first').squish,
      middle_name: middle_name.is_a?(String) ? middle_name.squish.presence : nil,
      last_name: event.dig('new_name', 'last').squish,
      prior_first_name: prior[:first_name],
      prior_last_name: prior[:last_name],
      dob: name_update_dob.iso8601,
    }
  end

  # This older change led to the name the newer pending one starts from.
  def carry_prior_name_back(newer)
    newer_payload = payload_of(newer)
    new_name = {
      first_name: event.dig('new_name', 'first'),
      last_name: event.dig('new_name', 'last'),
    }
    return unless follows?(new_name, prior_name_of(newer_payload), newer_payload)

    newer.update!(
      name_payload: newer_payload.merge(
        prior_first_name: event.dig('prior_name', 'first').squish,
        prior_last_name: event.dig('prior_name', 'last').squish,
      ),
    )
  end

  # Whether the name one change led to is the prior name of the next one, and the other pending
  # change is for the same date of birth as this one.
  def follows?(earlier_name, later_prior, other_payload)
    earlier_name.present? && later_prior.present? && other_payload.present? &&
      other_payload[:dob] == name_update_dob.iso8601 &&
      %i[first_name last_name].all? do |key|
        earlier_name[key].to_s.squish.casecmp?(later_prior[key].to_s.squish)
      end
  end

  def prior_name_of(payload)
    payload && { first_name: payload[:prior_first_name], last_name: payload[:prior_last_name] }
  end

  def payload_of(security_event)
    security_event.name_payload
  rescue Encryption::EncryptionError
    nil
  end

  def validate_subject_type
    return if subject_type == 'iss-sub'

    errors.add(
      :subject_type,
      t('risc.security_event.errors.subject_type_unsupported', expected_subject_type: 'iss-sub'),
      type: :subject_type_unsupported,
    )
  end

  def validate_sub
    if jwt_payload['sub'].present?
      errors.add(
        :sub, t('risc.security_event.errors.sub_unsupported'),
        type: :sub_unsupported
      )
    end
    if user.blank?
      errors.add(
        :sub, t('risc.security_event.errors.sub_not_found'),
        type: :sub_not_found
      )
    end
  end

  def validate_typ
    return if jwt_headers.blank?
    return if jwt_headers['typ'] == 'secevent+jwt'

    errors.add(
      :typ, t('risc.security_event.errors.typ_error', expected_typ: 'secevent+jwt'),
      type: :typ_error
    )
    @error_code = ErrorCodes::JWT_HDR
  end

  def validate_exp
    return if jwt_payload['exp'].blank?

    errors.add(:exp, t('risc.security_event.errors.exp_present'), type: :exp_present)
  end

  def client_id
    jwt_payload['iss']
  end

  def jti
    jwt_payload['jti']
  end

  def service_provider
    return @service_provider if defined?(@service_provider)

    @service_provider = ServiceProvider.find_by(issuer: client_id)
  end

  def event
    matching_event = events[event_type]
    matching_event.is_a?(Hash) ? matching_event : {}
  end

  def events
    jwt_payload['events'].is_a?(Hash) ? jwt_payload['events'] : {}
  end

  def subject
    event['subject'].is_a?(Hash) ? event['subject'] : {}
  end

  def event_type
    return nil if events.blank?

    matching_event_types = events.keys & SecurityEvent::EVENT_TYPES
    if matching_event_types.present?
      matching_event_types.first
    else
      events.keys.first
    end
  end

  def subject_type
    subject['subject_type']
  end

  def identity
    return if event.blank? || !service_provider
    return @identity if defined?(@identity)

    @identity = if service_provider.agency_id
                  identity_from_agency_identity
                else
                  identity_from_identity
                end
  end

  def identity_from_agency_identity
    AgencyIdentity.find_by(
      uuid: subject['sub'],
      agency_id: service_provider.agency_id,
    )
  end

  def identity_from_identity
    ServiceProviderIdentity.find_by(
      uuid: subject['sub'],
      service_provider: service_provider.issuer,
    )
  end

  def user
    identity&.user
  end

  def occurred_at
    occurred_at_int = Integer(event['occurred_at'], exception: false)
    Time.zone.at(occurred_at_int) if occurred_at_int
  end

  def extra_analytics_attributes
    {
      client_id: client_id,
      error_code: error_code,
      jti: jti,
      user_id: user&.uuid,
      event_type: event_type,
    }.tap do |attributes|
      unless @name_update_superseded.nil?
        attributes[:name_update_superseded] = @name_update_superseded
      end
    end
  end
end
