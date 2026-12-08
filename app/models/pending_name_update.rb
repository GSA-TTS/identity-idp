# frozen_string_literal: true

# A name of record change an allowed agency asserted for a user (see SecurityEventForm). It is
# applied to the active profile only when the user signs in and confirms it with their password
# (NameUpdateConfirmationForm). The new name is KMS-encrypted at rest, as GpoConfirmation is.
class PendingNameUpdate < ApplicationRecord
  PAYLOAD_ATTRIBUTES = %i[
    first_name middle_name last_name
    prior_first_name prior_last_name
    dob
  ].freeze

  belongs_to :user

  validates :issuer, :jti, :occurred_at, :expires_at, :encrypted_payload, presence: true

  scope :unexpired, -> { where('expires_at > ?', Time.zone.now) }

  # Records an update for the user, replacing an older one. An update that occurred before the one
  # already held is ignored, so out-of-order delivery can't roll a name back.
  # @return [PendingNameUpdate, nil] the held update, or nil when the incoming one was older
  def self.record!(user:, issuer:, jti:, occurred_at:, payload:)
    transaction do
      existing = lock.find_by(user:)
      next nil if existing && existing.occurred_at > occurred_at

      update = existing || new(user:)
      update.assign_attributes(
        issuer:,
        jti:,
        occurred_at:,
        expires_at: Time.zone.now + IdentityConfig.store.name_update_pending_expiration_days.days,
        payload:,
      )
      update.save!
      update
    end
  end

  # @return [PendingNameUpdate, nil] the update the user should be asked to confirm, if any
  def self.actionable_for(user)
    return nil unless IdentityConfig.store.name_update_from_agency_enabled
    return nil if user.active_profile.blank? || user.pending_profile.present?

    unexpired.find_by(user:)
  end

  # @param [Hash] payload_hash keys from PAYLOAD_ATTRIBUTES
  def payload=(payload_hash)
    @payload = nil
    self.encrypted_payload = encryptor.encrypt(
      payload_hash.to_h.symbolize_keys.slice(*PAYLOAD_ATTRIBUTES).to_json,
    )
  end

  # @return [Hash] symbolized keys from PAYLOAD_ATTRIBUTES
  def payload
    @payload ||= JSON.parse(encryptor.decrypt(encrypted_payload), symbolize_names: true)
  end

  def expired?
    expires_at <= Time.zone.now
  end

  private

  def encryptor
    Encryption::Encryptors::BackgroundProofingArgEncryptor.new
  end
end
