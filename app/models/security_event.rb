# frozen_string_literal: true

class SecurityEvent < ApplicationRecord
  AUTHORIZATION_FRAUD_DETECTED = 'https://schemas.login.gov/secevent/risc/event-type/authorization-fraud-detected'
  IDENTITY_FRAUD_DETECTED = 'https://schemas.login.gov/secevent/risc/event-type/identity-fraud-detected'
  # An allowed agency changed the person's name of record. Accepted only when
  # name_update_from_agency_enabled is on and the issuer is in name_update_allowed_issuers.
  NAME_OF_RECORD_CHANGED = 'https://schemas.login.gov/secevent/risc/event-type/name-of-record-changed'

  EVENT_TYPES = [
    AUTHORIZATION_FRAUD_DETECTED,
    IDENTITY_FRAUD_DETECTED,
    NAME_OF_RECORD_CHANGED,
  ].freeze

  NAME_PAYLOAD_ATTRIBUTES = %i[
    first_name middle_name last_name prior_first_name prior_last_name dob password_copy_updated
  ].freeze

  belongs_to :user

  # Name changes the user hasn't confirmed yet. The new name is KMS-encrypted, as GpoConfirmation
  # holds a letter's address, because verified PII can only be rewritten with the user's password.
  scope :pending_name_updates, -> {
    where(event_type: NAME_OF_RECORD_CHANGED).where.not(encrypted_payload: nil)
  }

  # @return [SecurityEvent, nil] the newest unexpired name change to ask the user to confirm, from
  #   an issuer that is still in name_update_allowed_issuers
  def self.pending_name_update_for(user)
    return unless IdentityConfig.store.name_update_from_agency_enabled
    return if user.active_profile.blank? || user.pending_profile.present?

    expires = IdentityConfig.store.name_update_pending_expiration_days.days.ago
    name_update = pending_name_updates
      .where(user:, created_at: expires.., issuer: IdentityConfig.store.name_update_allowed_issuers)
      .order(occurred_at: :desc).first
    name_update&.name_payload
    name_update
  rescue Encryption::EncryptionError => err
    # Sign-in goes on without the change. It stays held until it expires.
    NewRelic::Agent.notice_error(err)
    nil
  end

  def name_payload=(payload)
    self.encrypted_payload = encryptor.encrypt(payload.to_h.slice(*NAME_PAYLOAD_ATTRIBUTES).to_json)
  end

  def name_payload
    @name_payload ||= JSON.parse(encryptor.decrypt(encrypted_payload), symbolize_names: true)
  end

  # Only the middle and last names change; the rest of the verified PII is kept.
  # @param [Pii::Attributes] pii
  def apply_name_update(pii)
    pii.dup.tap do |updated|
      updated.middle_name = name_payload[:middle_name]
      updated.last_name = name_payload[:last_name]
    end
  end

  # Whether step 1 (NameOfRecordUpdateConcern) rewrote the password copy with this change
  def password_copy_updated?
    name_payload[:password_copy_updated] == true
  end

  def mark_password_copy_updated!
    update!(name_payload: name_payload.merge(password_copy_updated: true))
  end

  # @param [Pii::Attributes] pii
  def name_update_applied_to?(pii)
    pii.middle_name.to_s == name_payload[:middle_name].to_s &&
      pii.last_name.to_s == name_payload[:last_name].to_s
  end

  # @param [Pii::Attributes] pii
  # @return [Symbol, nil] why the change doesn't belong to this profile, if it doesn't
  def name_update_mismatch(pii)
    return :prior_name unless same_name?(:prior_first_name, pii.first_name) &&
                              same_name?(:prior_last_name, pii.last_name)
    return :first_name_changed unless same_name?(:first_name, pii.first_name)
    :dob unless pii.dob.present? &&
                DateParser.parse_legacy(pii.dob) == Date.iso8601(name_payload[:dob])
  end

  private

  def same_name?(key, value)
    name_payload[key].to_s.squish.casecmp?(value.to_s.squish)
  end

  def encryptor
    Encryption::Encryptors::BackgroundProofingArgEncryptor.new
  end
end
