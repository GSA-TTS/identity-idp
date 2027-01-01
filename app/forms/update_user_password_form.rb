# frozen_string_literal: true

class UpdateUserPasswordForm
  include ActiveModel::Model
  include FormPasswordValidator

  delegate :personal_key, to: :encryptor

  def initialize(user:, user_session: nil, required_password_change: false, analytics: nil)
    @user = user
    @user_session = user_session
    @required_password_change = required_password_change
    @analytics = analytics
    @validate_confirmation = true
  end

  def submit(params)
    @password = params[:password]
    @password_confirmation = params[:password_confirmation]
    success = valid? && process_valid_submission
    FormResponse.new(success: success, errors: errors, extra: extra_analytics_attributes)
  end

  private

  attr_reader :user, :user_session, :required_password_change, :analytics

  def process_valid_submission
    vault = SiteKeys::Vault.new(user:, user_session: user_session || {}, analytics:)
    expected_fingerprint = vault.stored_fingerprint
    rewrapped_site_key = rewrap_site_key(vault)
    rewrapped_unlock_key = rewrap_unlock_key
    return false if errors.any?

    ActiveRecord::Base.transaction do
      user.update!(password: password)
      vault.store_rewrapped!(rewrapped_site_key, expected_fingerprint:)
      unlock_key_vault.store_password_wrap!(rewrapped_unlock_key)
    end
    encrypt_user_profiles
    unlock_key_vault.sync!
    true
  rescue SiteKeys::ConcurrentChangeError
    # The password change rolled back, so the password and the key still match.
    errors.add(:password, I18n.t('errors.general'), type: :site_key_changed)
    false
  end

  # A key that is not unlocked here has nothing to re-wrap, and the change goes ahead. If the key
  # is unlocked but its session copy cannot be read, or wrapping it under the new password fails,
  # the change stops here and the person can try again.
  def rewrap_site_key(vault)
    return unless vault.unlocked?

    rewrapped = vault.wrap_cached_key(password)
    if rewrapped.nil?
      raise Encryption::EncryptionError, 'cached site key could not be read'
    end

    rewrapped
  rescue Encryption::EncryptionError
    errors.add(:password, I18n.t('errors.general'), type: :site_key_rewrap_failed)
    nil
  end

  # Passkey wraps of the unlock key don't change with the password, so passkeys keep working.
  def rewrap_unlock_key
    unlock_key_vault.wrap_for_password(password)
  rescue Encryption::EncryptionError
    errors.add(:password, I18n.t('errors.general'), type: :unlock_key_rewrap_failed)
    nil
  end

  def unlock_key_vault
    @unlock_key_vault ||= UnlockKeys::Vault.new(user:, user_session: user_session || {}, analytics:)
  end

  def encrypt_user_profiles
    return if user.active_or_pending_profile.blank?

    encryptor.encrypt
    encrypt_attempt_events
  end

  def encryptor
    @encryptor ||= UserProfilesEncryptor.new(
      user: user,
      user_session: user_session,
      password: password,
    )
  end

  def extra_analytics_attributes
    {
      active_profile_present: user.active_profile.present?,
      pending_profile_present: user.pending_profile.present?,
      user_id: user.uuid,
      required_password_change: required_password_change,
    }
  end

  def encrypt_attempt_events
    return if user.active_profile.blank?
    return if user_session.blank?

    decrypted_events = AttemptsApi::Cacher.new(user, user_session).fetch
    return if decrypted_events.blank?

    user
      .active_profile
      .reencrypt_user_proofing_events(password:, personal_key:, attempt_events: decrypted_events)
  end
end
