# frozen_string_literal: true

# Applies a PendingNameUpdate to the user's active profile once they confirm it with their
# password. Only the middle and last names change: the update is discarded unless the agency's
# prior name and date of birth match the profile and the first name is unchanged.
#
# The profile is rewritten in place, as a password change rewrites it: verified_at, idv_level and
# activated_at are kept, because no identity verification happened. Re-encrypting issues a new
# personal key, which the caller shows the user.
class NameUpdateConfirmationForm
  include ActiveModel::Model

  validates :password, presence: true
  validate :validate_password

  attr_reader :user, :password, :pending_update, :user_session, :personal_key

  def initialize(user:, password:, pending_update:, user_session:)
    @user = user
    @password = password
    @pending_update = pending_update
    @user_session = user_session
  end

  def submit
    return FormResponse.new(success: false, errors:, extra:) unless valid?

    decrypted_pii = profile.decrypt_pii(password)
    @mismatch_reason = mismatch_reason(decrypted_pii)

    if @mismatch_reason
      pending_update.destroy!
      errors.add(:name_update, I18n.t('users.name_update.mismatch'), type: :mismatch)
    else
      apply(decrypted_pii)
    end

    FormResponse.new(success: errors.empty?, errors:, extra:)
  end

  def mismatch?
    @mismatch_reason.present?
  end

  private

  def validate_password
    return if password.blank? || user.valid_password?(password)
    errors.add(:password, :password_incorrect, type: :password_incorrect)
  end

  def profile
    @profile ||= user.active_profile
  end

  def payload
    pending_update.payload
  end

  # @param [Pii::Attributes] pii
  # @return [Symbol, nil]
  def mismatch_reason(pii)
    return :prior_name if !same_name?(payload[:prior_first_name], pii.first_name) ||
                          !same_name?(payload[:prior_last_name], pii.last_name)
    return :first_name_changed if !same_name?(payload[:first_name], pii.first_name)
    return :dob if !same_dob?(payload[:dob], pii.dob)
    nil
  end

  def same_name?(left, right)
    left.to_s.squish.casecmp?(right.to_s.squish)
  end

  def same_dob?(left, right)
    DateParser.parse_legacy(left) == DateParser.parse_legacy(right)
  rescue Date::Error, TypeError, NoMethodError
    false
  end

  # @param [Pii::Attributes] pii
  def apply(pii)
    updated_pii = pii.dup
    updated_pii.middle_name = payload[:middle_name]
    updated_pii.last_name = payload[:last_name]

    attempt_events = decrypt_attempt_events

    Profile.transaction do
      @personal_key = profile.encrypt_pii(updated_pii, password)
      profile.proofing_components = (profile.proofing_components || {}).merge(
        'name_of_record_update' => {
          'issuer' => pending_update.issuer,
          'occurred_at' => pending_update.occurred_at.iso8601,
          'applied_at' => Time.zone.now.iso8601,
        },
      )
      profile.save!
      pending_update.destroy!
    end

    if attempt_events.present?
      profile.reencrypt_recovery_attempts_data(attempt_events:, personal_key: @personal_key)
    end

    Pii::Cacher.new(user, user_session).save_decrypted_pii(updated_pii, profile.id)
  end

  # Saved verification history is also encrypted with the personal key, so it has to be
  # re-encrypted with the new one, as VerifyPasswordForm and fix_broken_personal_key_url do.
  def decrypt_attempt_events
    events_json = profile.user_proofing_event&.decrypt_events(password:)
    JSON.parse(events_json) if events_json.present?
  end

  def extra
    {
      issuer: pending_update.issuer,
      mismatch_reason: @mismatch_reason,
    }
  end
end
