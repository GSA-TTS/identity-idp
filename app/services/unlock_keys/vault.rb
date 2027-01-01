# frozen_string_literal: true

module UnlockKeys
  # Lets a passkey open what a password opens: a person's verified profile attributes and site key.
  #
  # Each person may have an unlock key, 32 random bytes that encrypt a second copy of those
  # secrets. The unlock key is stored only wrapped: under the password (scrypt and KMS, like the
  # profile itself) and under the WebAuthn PRF output of each passkey that supports it (HKDF and
  # KMS). KMS alone opens none of them. While the key is open it is kept in the session encrypted
  # with the session KMS key, the way the site key vault keeps the site key.
  #
  # The unlock key is created the first time the password is entered while there is something to
  # protect, and a passkey is wrapped once it has been used in a session where the key is open.
  # Copies are written lazily: whenever the unlock key and a plaintext secret are both in the
  # session, the missing copy of that secret is written. No backfill is needed.
  class Vault
    SESSION_KEY = :encrypted_unlock_key
    CHECK_SESSION_KEY = :unlock_key_check
    PENDING_SESSION_KEY = :encrypted_pending_passkey_unlock

    KEY_BYTES = 32
    # The value every passkey's PRF is evaluated at (WebAuthn Level 3 §10.1.4), base64-encoded. It
    # is fixed because a passkey-first sign-in does not know whose passkey it will get. Changing it
    # changes every PRF result, so every passkey wrap would have to be made again.
    PRF_SALT = Base64.strict_encode64(
      OpenSSL::Digest.digest('SHA256', 'login.gov passkey unlock key v1'),
    ).freeze
    PRF_OUTPUT_BYTES = 32
    KEY_CHECK_INFO = 'login.gov unlock key check'

    PASSWORD_KMS_CONTEXT = 'unlock-key-password'
    PRF_KMS_CONTEXT = 'unlock-key-webauthn-prf'
    PII_KMS_CONTEXT = 'pii-unlock-key'
    SITE_KEY_KMS_CONTEXT = 'site-key-unlock-key'

    attr_reader :user, :user_session

    def self.enabled?
      FeatureManagement.passkey_unlock_enabled?
    end

    # @return [String, nil] the PRF salt for the browser to evaluate, while the feature is enabled
    def self.prf_salt
      PRF_SALT if enabled?
    end

    def initialize(user:, user_session:, analytics: nil)
      @user = user
      @user_session = user_session
      @analytics = analytics
    end

    # Called after a verified passkey assertion in which the authenticator verified the user.
    #
    # @param webauthn_configuration [WebauthnConfiguration] the passkey that signed the assertion
    # @param prf_output [String, nil] the base64-encoded PRF result the browser returned
    # @param create [Boolean] whether the passkey may create a key that has nothing to open yet, for
    #   an account with no password that is about to save its verified profile attributes
    # @return [Symbol] :unlocked when the passkey opened the unlock key, :wrapped when the passkey
    #   can open it from now on, :pending when the passkey will be wrapped once the password or
    #   another passkey opens the key in this session, :unsupported when the browser or passkey
    #   returned no PRF result, or :failed
    def unlock_with_passkey(webauthn_configuration, prf_output, create: false)
      secret = decode_prf_output(prf_output)
      return track(:unsupported) if secret.nil?

      outcome = open_with_passkey(webauthn_configuration, secret)
      if outcome == :unlocked
        open_secrets!
        # With no password to enter, this may be the only way another passkey gets the key
        complete_pending!(except: webauthn_configuration)
      else
        # The first passkey can create the key while the password has opened what it protects.
        # The password wrap is added the next time the password is entered.
        create_key!(nil) if create ? openable_by_none? : record.nil? && replaceable?
        if cached_key
          store_passkey_wrap!(webauthn_configuration, secret, cached_key)
          outcome = :wrapped
        else
          outcome = remember_pending(webauthn_configuration, secret)
        end
      end
      sync!
      track(outcome)
    rescue Encryption::EncryptionError, ActiveRecord::ActiveRecordError => err
      track(:failed, error: err.class.name)
    end

    # Called whenever the person enters their correct password. Opens the unlock key, or creates
    # one when there is something for it to protect, then wraps a passkey that was waiting for the
    # password and writes any missing copies.
    def unlock_with_password(password)
      if cached_key
        # Opened with a passkey: make sure the password opens it too, since the password may have
        # changed in another session while the key was locked there.
        add_password_wrap(password) if !open_with_password(password)
      elsif !open_with_password(password) && replaceable?
        create_key!(password)
      end
      complete_pending! if cached_key
      sync!
    rescue Encryption::EncryptionError, ActiveRecord::ActiveRecordError => err
      track(:failed, error: err.class.name)
    end

    # The unlock key wrapped under a new password, made before the password changes. Passkey wraps
    # don't depend on the password, so passkeys keep working. A key that is not open here keeps its
    # old wrap: its passkeys still open it, and the next password prompt either rewraps it (when a
    # passkey opened it first) or replaces it.
    # @return [Array(String, String), nil] the wrap and the key check it is for
    # @raise [Encryption::EncryptionError]
    def wrap_for_password(new_password)
      key = cached_key
      [wrap_under_password(key, new_password), key_check(key)] if key
    end

    # Stores the wrap `wrap_for_password` made, inside the transaction that changes the password.
    def store_password_wrap!(wrap)
      return if wrap.nil?

      encrypted_key_password, expected_check = wrap
      current = UnlockKey.lock.find_by(user_id: user.id)
      return if current.nil? || current.key_check != expected_check

      current.update!(encrypted_key_password:)
      user.association(:unlock_key).target = current
    end

    # Writes the copies that are missing, from whatever plaintext the session holds.
    def sync!
      key = cached_key
      return if key.nil?

      sync_profiles!(key)
      sync_site_key!(key)
    rescue Encryption::EncryptionError, ActiveRecord::ActiveRecordError => err
      track(:failed, error: err.class.name)
    end

    def unlocked?
      cached_key.present?
    end

    # The profile attributes of an account that has no password to encrypt them with.
    # @param pii [Pii::Attributes]
    # @raise [Encryption::EncryptionError] if the unlock key is not open
    def encrypt_pii(pii)
      key = cached_key
      raise Encryption::EncryptionError, 'unlock key is not open' if key.nil?

      pii_encryptor(key).encrypt(pii.to_json, user_uuid: user.uuid)
    end

    private

    attr_reader :analytics

    def record
      user.unlock_key
    end

    # @return [Symbol, nil] :unlocked, or nil when this passkey has no usable wrap
    def open_with_passkey(webauthn_configuration, secret)
      wrap = record && WebauthnUnlockWrap.find_by(
        unlock_key_id: record.id,
        webauthn_configuration_id: webauthn_configuration.id,
      )
      return if wrap.nil?

      key = decode(prf_encryptor(secret).decrypt(wrap.encrypted_key, user_uuid: user.uuid))
      return if !matches_record?(key)

      cache(key)
      :unlocked
    rescue Encryption::DecipherError
      # A wrap made from a different PRF result. It is replaced once the unlock key is open.
      nil
    end

    # @return [Boolean] whether the password opened the unlock key
    def open_with_password(password)
      return false if record&.encrypted_key_password.blank?

      key = decode(
        password_encryptor(password).decrypt(record.encrypted_key_password, user_uuid: user.uuid),
      )
      return false if !matches_record?(key)

      cache(key)
      true
    rescue Encryption::DecipherError
      false
    end

    def add_password_wrap(password)
      record.update!(encrypted_key_password: wrap_under_password(cached_key, password))
    end

    # A missing unlock key is created only for a person with something for it to open. An existing
    # one that the correct password does not open (wrapped under an earlier password, or made by a
    # passkey before the password was entered) is replaced only when no passkey opens it either.
    # Otherwise the next time a passkey opens it while the password is entered, the password wrap
    # is made again; a password alone never takes away a passkey's ability to unlock.
    def replaceable?
      if record.nil?
        pii_cacher.exists_in_session? || site_key_vault.unlocked?
      else
        record.webauthn_unlock_wraps.none?
      end
    end

    # Without a password, a key is lost once no passkey opens it, and so is what it encrypted.
    def openable_by_none?
      cached_key.nil? && (record.nil? || record.webauthn_unlock_wraps.none?)
    end

    # A passkey used earlier in this session is wrapped once the password or another passkey opens
    # the unlock key.
    # @param except [WebauthnConfiguration, nil] a passkey whose wrap already works, and is kept
    def complete_pending!(except: nil)
      pending = take_pending
      return if pending.nil? || pending['id'] == except&.id

      webauthn_configuration = user.webauthn_configurations.find_by(id: pending['id'])
      return if webauthn_configuration.nil?

      store_passkey_wrap!(webauthn_configuration, decode(pending['prf']), cached_key)
      track(:wrapped)
    end

    def remember_pending(webauthn_configuration, secret)
      user_session[PENDING_SESSION_KEY] = SessionEncryptor.new.kms_encrypt(
        { id: webauthn_configuration.id, prf: encode(secret) }.to_json,
      )
      :pending
    end

    def take_pending
      encrypted = user_session.delete(PENDING_SESSION_KEY)
      JSON.parse(SessionEncryptor.new.kms_decrypt(encrypted)) if encrypted.present?
    end

    # Creates the unlock key, replacing one the password could not open along with every wrap and
    # copy made with it.
    # @param password [String, nil] the password to wrap it under, if it was just entered
    def create_key!(password)
      key = SecureRandom.random_bytes(KEY_BYTES)
      UnlockKey.transaction(requires_new: true) do
        UnlockKey.forget_for!(user) if record.present?
        UnlockKey.create!(
          user:,
          key_check: key_check(key),
          encrypted_key_password: wrap_under_password(key, password),
        )
      end
      user.reload_unlock_key
      cache(key)
    end

    def wrap_under_password(key, password)
      return if password.nil?

      password_encryptor(password).encrypt(encode(key), user_uuid: user.uuid)
    end

    def store_passkey_wrap!(webauthn_configuration, secret, key)
      encrypted_key = prf_encryptor(secret).encrypt(encode(key), user_uuid: user.uuid)
      wrap = WebauthnUnlockWrap.find_or_initialize_by(
        webauthn_configuration_id: webauthn_configuration.id,
      )
      wrap.update!(unlock_key: record, encrypted_key:)
    end

    # The profile copies are opened together or not at all: a session that holds only some of
    # them would look unlocked, and changing the password would then lose the rest.
    def open_secrets!
      key = cached_key
      open_profiles!(key)
      open_site_key!(key)
    end

    def open_profiles!(key)
      return if pii_cacher.exists_in_session?

      profiles = [user.pending_profile, user.active_profile].compact.uniq
      return if profiles.empty?
      return if profiles.any? { |profile| profile.encrypted_pii_unlock_key_multi_region.blank? }

      decrypted = profiles.map do |profile|
        [profile, pii_encryptor(key).decrypt(
          profile.encrypted_pii_unlock_key_multi_region, user_uuid: user.uuid
        )]
      end
      decrypted.each do |profile, json|
        pii_cacher.save_decrypted_pii(Pii::Attributes.new_from_json(json), profile.id)
      end
    end

    def open_site_key!(key)
      return if site_key_vault.unlocked?

      site_key = SiteKey.find_by(user_id: user.id)
      return if site_key&.encrypted_private_key_unlock_key.blank?

      private_key = decode(
        site_key_encryptor(key).decrypt(
          site_key.encrypted_private_key_unlock_key, user_uuid: user.uuid
        ),
      )
      site_key_vault.cache_unlocked(private_key)
    end

    # Profiles are looked up afresh, since one may have been created or re-encrypted in this
    # request after the user's profile associations were loaded.
    def sync_profiles!(key)
      profile_ids = user_session[:encrypted_profiles]&.keys
      return if profile_ids.blank?

      Profile.where(user_id: user.id, id: profile_ids).find_each do |profile|
        next if profile.encrypted_pii_unlock_key_multi_region.present?

        pii = pii_cacher.fetch(profile.id)
        next if pii.nil?

        profile.update!(
          encrypted_pii_unlock_key_multi_region: pii_encryptor(key).encrypt(
            pii.to_json, user_uuid: user.uuid
          ),
        )
      end
    end

    def sync_site_key!(key)
      site_key = SiteKey.find_by(user_id: user.id)
      return if site_key.nil? || site_key.encrypted_private_key_unlock_key.present?

      private_key = site_key_vault.private_key
      return if private_key.nil?

      site_key.update!(
        encrypted_private_key_unlock_key: site_key_encryptor(key).encrypt(
          encode(private_key), user_uuid: user.uuid
        ),
      )
    end

    def cache(key)
      user_session[SESSION_KEY] = SessionEncryptor.new.kms_encrypt(encode(key))
      user_session[CHECK_SESSION_KEY] = key_check(key)
      key
    end

    # The cached key counts only while it is the one stored, so a key replaced by another session
    # is not used to write copies nobody can open.
    def cached_key
      return if record.nil? || user_session[SESSION_KEY].blank?
      return if user_session[CHECK_SESSION_KEY] != record.key_check

      decode(SessionEncryptor.new.kms_decrypt(user_session[SESSION_KEY]))
    rescue Encryption::EncryptionError, ArgumentError
      nil
    end

    def matches_record?(key)
      record.present? && ActiveSupport::SecurityUtils.secure_compare(
        key_check(key), record.key_check
      )
    end

    # A one-way value derived from the key, safe to store beside it: the key is 256 random bits.
    def key_check(key)
      OpenSSL::HMAC.hexdigest('SHA256', key, KEY_CHECK_INFO)
    end

    def decode_prf_output(prf_output)
      return if prf_output.blank?

      secret = Base64.strict_decode64(prf_output)
      secret if secret.bytesize == PRF_OUTPUT_BYTES
    rescue ArgumentError
      nil
    end

    def password_encryptor(password)
      Encryption::Encryptors::PiiEncryptor.new(password, kms_context: PASSWORD_KMS_CONTEXT)
    end

    def prf_encryptor(secret)
      Encryption::Encryptors::UnlockKeyEncryptor.new(secret, kms_context: PRF_KMS_CONTEXT)
    end

    def pii_encryptor(key)
      Encryption::Encryptors::UnlockKeyEncryptor.new(key, kms_context: PII_KMS_CONTEXT)
    end

    def site_key_encryptor(key)
      Encryption::Encryptors::UnlockKeyEncryptor.new(key, kms_context: SITE_KEY_KMS_CONTEXT)
    end

    def pii_cacher
      @pii_cacher ||= Pii::Cacher.new(user, user_session, analytics:)
    end

    def site_key_vault
      @site_key_vault ||= SiteKeys::Vault.new(user:, user_session:, analytics:)
    end

    def encode(bytes)
      Base64.strict_encode64(bytes)
    end

    def decode(text)
      Base64.strict_decode64(text)
    end

    def track(outcome, error: nil)
      analytics&.passkey_unlock_attempted(outcome: outcome.to_s, error:)
      outcome
    end
  end
end
