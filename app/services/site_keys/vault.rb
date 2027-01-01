# frozen_string_literal: true

module SiteKeys
  # Opens a person's site key with their password and keeps the key KMS-encrypted in
  # the session, beside a fingerprint of the stored wrap so this session treats the key as locked
  # again when another session rewraps or deletes it.
  class Vault
    SESSION_KEY = :encrypted_site_key
    FINGERPRINT_SESSION_KEY = :site_key_fingerprint
    UNAVAILABLE_SESSION_KEY = :site_key_unavailable
    # An AES-256 key (FIPS 197) that the service provider's page imports into WebCrypto.
    KEY_BYTES = 32

    attr_reader :user, :user_session

    def initialize(user:, user_session:, analytics: nil)
      @user = user
      @user_session = user_session
      @analytics = analytics
    end

    # Opens the key with the password just entered. A key is created only when `create` is set,
    # so a person who never signs in to a listed client never gets one.
    # @return [String, nil] the 32-byte key
    # @raise [MismatchError, Encryption::EncryptionError]
    def unlock(password, create: false)
      private_key = if record&.encrypted_private_key.present?
                      cipher.unwrap(record.encrypted_private_key, password)
                    elsif record
                      raise Encryption::EncryptionError, 'site key wrap is missing'
                    elsif create
                      create!(password)
                    end
      cache(private_key) if private_key
      private_key
    end

    # Called when the password is correct but the stored key won't open with it.
    # That happens when the password changed but the site key couldn't be re-encrypted,
    # so it's still encrypted under the old password.
    #
    # If no other session has changed the key since, deletes the stale key and,
    # when `create` is set, stores a new one. Then opens whatever key is stored now.
    # @return [Symbol] :replaced, :removed when no new key was wanted, or :reopened when another
    #   session changed the key first
    # @raise [MismatchError, Encryption::EncryptionError, ActiveRecord::ActiveRecordError]
    def replace!(password, create:)
      new_wrap = cipher.wrap(SecureRandom.random_bytes(KEY_BYTES), password) if create

      outcome = swap_stale_row!(new_wrap)
      user.reload_site_key
      analytics&.site_key_created if outcome == :replaced
      unlock(password)
      outcome
    end

    # @return [String, nil] the key wrapped under the new password; nil while it is locked here
    def wrap_cached_key(new_password)
      private_key = cached_private_key
      cipher.wrap(private_key, new_password) if private_key
    end

    # Stores the wrap `wrap_cached_key` made, inside the transaction that changes the password.
    # A key locked in this session keeps its old wrap; the next sign-in finds it stale and starts
    # over. A key deleted since needs nothing.
    # @raise [ConcurrentChangeError] when another session changed the key since, so the password
    #   change rolls back instead of leaving the key under a different password
    def store_rewrapped!(encrypted_private_key, expected_fingerprint:)
      return if encrypted_private_key.nil?

      current = SiteKey.lock.find_by(user_id: user.id)
      return if current.nil?
      raise ConcurrentChangeError if fingerprint_of(current) != expected_fingerprint

      current.update!(encrypted_private_key:)
      user.association(:site_key).target = current
      remember_fingerprint
    end

    def stored_fingerprint
      fingerprint
    end

    def unlocked?
      user_session[SESSION_KEY].present? &&
        user_session[FINGERPRINT_SESSION_KEY].present? &&
        user_session[FINGERPRINT_SESSION_KEY] == fingerprint
    end

    # The password would open the key but has not been entered in this session.
    def locked?
      record&.encrypted_private_key.present? && !unlocked?
    end

    def unavailable?
      user_session[UNAVAILABLE_SESSION_KEY].present?
    end

    def mark_unavailable
      user_session[UNAVAILABLE_SESSION_KEY] = true
    end

    def clear_unavailable
      user_session.delete(UNAVAILABLE_SESSION_KEY)
    end

    # What the person must do before the site key can be released in this session.
    # @return [Symbol] :ready, :needs_password or :unavailable
    def status
      return :ready if unlocked?
      return :unavailable if unavailable?

      :needs_password
    end

    # Keeps a key opened some other way, such as with a passkey, as a password unlock would.
    def cache_unlocked(private_key)
      cache(private_key)
      clear_unavailable
    end

    # @return [String, nil] the 32-byte key, while it is unlocked in this session
    def private_key
      cached_private_key
    end

    private

    attr_reader :analytics

    def record
      user.site_key
    end

    def cipher
      @cipher ||= Cipher.new(user)
    end

    # Deletes the stale row and inserts its replacement in one savepointed transaction, so a
    # failed insert keeps the old row. A row another session wrote meanwhile is left alone.
    def swap_stale_row!(new_wrap)
      SiteKey.transaction(requires_new: true) do
        current = SiteKey.lock.find_by(user_id: user.id)
        next :reopened if current && fingerprint_of(current) != fingerprint

        current&.forget_password!
        next :removed unless new_wrap

        SiteKey.create!(user:, encrypted_private_key: new_wrap)
        :replaced
      end
    rescue ActiveRecord::RecordNotUnique
      :reopened
    end

    # The savepoint keeps a lost race with another session from poisoning an enclosing
    # transaction; the winner's key is opened instead.
    def create!(password)
      private_key = SecureRandom.random_bytes(KEY_BYTES)
      SiteKey.transaction(requires_new: true) do
        SiteKey.create!(
          user:,
          encrypted_private_key: cipher.wrap(private_key, password),
        )
      end
      user.reload_site_key
      analytics&.site_key_created
      private_key
    rescue ActiveRecord::RecordNotUnique
      cipher.unwrap(user.reload_site_key.encrypted_private_key, password)
    end

    def cache(private_key)
      user_session[SESSION_KEY] =
        SessionEncryptor.new.kms_encrypt(Base64.strict_encode64(private_key))
      remember_fingerprint
      private_key
    end

    def remember_fingerprint
      user_session[FINGERPRINT_SESSION_KEY] = fingerprint
    end

    def fingerprint
      fingerprint_of(record)
    end

    def fingerprint_of(site_key)
      Digest::SHA256.hexdigest(site_key.encrypted_private_key.to_s) if site_key
    end

    def cached_private_key
      return unless unlocked?

      encoded = SessionEncryptor.new.kms_decrypt(user_session[SESSION_KEY])
      decode_cached_private_key(encoded)
    rescue Encryption::EncryptionError => err
      analytics&.site_key_unlock_failed(error: err.message, replaced: false)
      nil
    end

    def decode_cached_private_key(encoded)
      Base64.strict_decode64(encoded)
    rescue ArgumentError => err
      analytics&.site_key_unlock_failed(error: err.message, replaced: false)
      nil
    end
  end
end
