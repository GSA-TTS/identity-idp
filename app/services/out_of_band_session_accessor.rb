# frozen_string_literal: true

# Provides a wrapper for accessing the redis cache out-of-band (using only the
# session UUID) instead of having access to the user session from Devise/Warden.
# Should only used outside of a normal browser session (such as the OpenID
# Connect API or remote SAML Logout).
class OutOfBandSessionAccessor
  attr_reader :session_uuid

  PLACEHOLDER_REQUEST = ActionDispatch::TestRequest.create.freeze

  def initialize(session_uuid, session_store = nil)
    @session_uuid = session_uuid
    @session_store = session_store
  end

  def ttl
    return 0 if expires_at.nil?
    return (expires_at - Time.zone.now).to_i
  end

  def expires_at
    return @expires_at if defined?(@expires_at)
    uuid = Rack::Session::SessionId.new(session_uuid)
    expires_at = session_store.instance_eval do
      with_redis_connection { |client| client.expiretime(prefixed(uuid)) }
    end

    if expires_at >= 0
      @expires_at = ActiveSupport::TimeZone['UTC'].at(expires_at).in_time_zone(Time.zone)
    else
      @expires_at = Time.zone.now
    end
  end

  # @return [Pii::Attributes, nil]
  def load_pii(profile_id)
    session = session_data.dig('warden.user.user.session')
    Pii::Cacher.new(nil, session).fetch(profile_id) if session
  end

  # @return [Pii::Attributes, nil]
  def load_idv_resolution_stepdown_pii(issuer:)
    data = session_data.dig('warden.user.user.session', :idv_resolution_stepdown)

    return if data.blank? || data[:encrypted_pii].blank?
    return if data[:issuer] != issuer

    pii_json = SessionEncryptor.new.kms_decrypt(data[:encrypted_pii])

    Pii::Attributes.new_from_hash(JSON.parse(pii_json, symbolize_names: true))
  end

  def load_stepdown_document_capture_session_uuid(issuer:)
    data = session_data.dig('warden.user.user.session', :idv_resolution_stepdown)

    return if data.blank?
    return if data[:issuer] != issuer

    data[:document_capture_session_uuid]
  end

  def load_idv_stepdown_time(issuer:)
    data = session_data.dig('warden.user.user.session', :idv_resolution_stepdown)
    return if data.blank?
    return if data[:issuer] != issuer

    Time.zone.parse(data[:stepped_down_at].to_s) if data[:stepped_down_at].present?
  end

  # @return [String, nil]
  def load_web_locale
    session_data.dig('warden.user.user.session', :web_locale)
  end

  # @return [String, nil] the person's 32-byte site key, cached KMS-encrypted in the
  # session while it is unlocked and matching the current stored wraps; nil when locked, stale,
  # or transiently unreadable.
  def load_site_key(user:, analytics: nil)
    session = session_data.dig('warden.user.user.session')
    return unless user && session

    SiteKeys::Vault.new(user:, user_session: session, analytics:).private_key
  end

  # @return [X509::Attributes]
  def load_x509
    X509::Attributes.new_from_json(session_data.dig('warden.user.user.session', :decrypted_x509))
  end

  def authentication_event_at
    user_session = session_data['warden.user.user.session'] || {}
    AuthMethodsSession.new(user_session:).last_authentication_event_at
  end

  def destroy
    session_store.send(
      :delete_session,
      PLACEHOLDER_REQUEST,
      Rack::Session::SessionId.new(session_uuid),
      drop: true,
    )
  end

  # @api private
  # Only used for convenience in tests
  def put_empty_user_session(expiration = 5.minutes)
    data = { test_data: true }
    put(data, expiration)
  end

  # @api private
  # Only used for convenience in tests
  # @param [Pii::Attributes] pii
  # @param [#to_s] profile_id
  def put_pii(profile_id:, pii:, expiration: 5.minutes)
    data = {
      encrypted_profiles: { profile_id.to_s => SessionEncryptor.new.kms_encrypt(pii.to_h.to_json) },
    }

    put(data, expiration)
  end

  # @api private
  # Only used for convenience in tests
  # @param [Pii::Attributes] pii
  # @param [#to_s] document_capture_session_uuid
  # @param [#to_s] issuer string
  def put_idv_resolution_stepdown(issuer:, document_capture_session_uuid:, pii:,
                                  expiration: 5.minutes, stepped_down_at: Time.zone.now)
    data = {
      idv_resolution_stepdown: {
        issuer:,
        encrypted_pii: SessionEncryptor.new.kms_encrypt(pii.to_h.to_json),
        document_capture_session_uuid:,
        stepped_down_at:,
      },
    }

    put(data, expiration)
  end

  # @api private
  # Only used for convenience in tests
  # @param [X509::Attributes] piv_cert_info
  def put_x509(piv_cert_info, expiration = 5.minutes)
    data = {
      decrypted_x509: piv_cert_info.to_h.to_json,
    }

    put(data, expiration)
  end

  # @api private
  # Only used for convenience in tests
  # @param [String] locale
  def put_locale(locale, expiration = 5.minutes)
    put({ web_locale: locale }, expiration)
  end

  # @api private
  # Seeds the cached site key the way `SiteKeys::Vault` does at sign-in, for tests.
  def put_site_key(private_key, expiration = 5.minutes, user: nil)
    data = {
      encrypted_site_key: SessionEncryptor.new.kms_encrypt(Base64.strict_encode64(private_key)),
    }
    if user
      data[:site_key_fingerprint] =
        SiteKeys::Vault.new(user:, user_session: {}).stored_fingerprint
    end
    put(data, expiration)
  end

  # @api private
  # Only used for convenience in tests
  def exists?
    session_data.present?
  end

  private

  def put(data, expiration = 5.minutes)
    existing_user_session = session_data.dig('warden.user.user.session')
    new_session_data = {
      'warden.user.user.session' => data.to_h.merge(existing_user_session.to_h),
    }

    session_store.send(
      :write_session,
      PLACEHOLDER_REQUEST,
      Rack::Session::SessionId.new(session_uuid),
      new_session_data,
      expire_after: expiration.to_i,
    )
  end

  # @return [Hash]
  def session_data
    return {} unless session_uuid
    uuid = Rack::Session::SessionId.new(session_uuid)
    @session_data ||= session_store.instance_eval do
      with_redis_connection do |client|
        load_session_from_redis(
          client,
          PLACEHOLDER_REQUEST,
          uuid,
        )
      end
    end || {}
  end

  def session_store
    @session_store ||= begin
      config = Rails.application.config
      config.session_store.new({}, config.session_options)
    end
  end
end
