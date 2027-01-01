# frozen_string_literal: true

# Applies a name of record change an allowed agency sent (SecurityEvent.pending_name_update_for)
# during sign-in, in two steps:
#
# 1. When the password is entered (before MFA), rewrite the password copy of the verified PII with
#    the new middle and last name. Only then is the password available.
#    The change records that this step ran, and step 2 runs only for a change that has it.
# 2. Once fully authenticated, issue a new personal key for the recovery copy from the cached PII
#    and show it, as fix_broken_personal_key_url does. Rotating the key needs MFA, so a password
#    alone can't replace it. Without a password at sign-in (PIV/CAC), the existing password page
#    asks for it first.
#
# The profile keeps its verified_at and idv_level: no identity verification happened.
module NameOfRecordUpdateConcern
  extend ActiveSupport::Concern

  private

  # @param [Pii::Attributes] pii the active profile's PII, just decrypted with the password
  def apply_name_update_to_password_copy(password, pii)
    name_update = SecurityEvent.pending_name_update_for(current_user)
    return if name_update.blank? || pii.blank? || name_update.password_copy_updated?

    if name_update.name_update_applied_to?(pii)
      # The profile got this name another way (for example by verifying again): nothing to apply.
      name_update.update!(encrypted_payload: nil)
      analytics.name_update_applied(
        success: false, issuer: name_update.issuer, mismatch_reason: :already_current,
      )
      return
    end

    if (mismatch_reason = name_update.name_update_mismatch(pii))
      name_update.update!(encrypted_payload: nil)
      analytics.name_update_applied(success: false, issuer: name_update.issuer, mismatch_reason:)
      user_session[:name_update_discarded] = true
      return
    end

    profile = current_user.active_profile
    updated_pii = name_update.apply_name_update(pii)
    profile.encrypt_password_pii(updated_pii, password)
    Profile.transaction do
      profile.save!
      name_update.mark_password_copy_updated!
    end
    Pii::Cacher.new(current_user, user_session).save_decrypted_pii(updated_pii, profile.id)
  end

  # Step 2, from after_sign_in_path_for.
  # @return [String, nil] where to send the user next, if a name update needs them
  def name_update_after_sign_in_url
    flash[:error] = t('users.name_update.mismatch') if user_session.delete(:name_update_discarded)
    name_update = SecurityEvent.pending_name_update_for(current_user)
    return if name_update.blank?

    pii = Pii::Cacher.new(current_user, user_session).fetch(current_user.active_profile.id)
    if pii.present? && name_update.password_copy_updated?
      if name_update.name_update_applied_to?(pii)
        return name_update_personal_key_url(name_update, pii)
      end

      # The profile changed after step 1: the change no longer applies.
      name_update.update!(encrypted_payload: nil)
      return
    end

    # Signed in without a password (PIV/CAC), or the change arrived after sign-in: ask for it on
    # the existing password page, which runs step 1 and comes back here.
    user_session[:needs_new_personal_key] = true
    capture_password_url
  end

  def name_update_personal_key_url(name_update, pii)
    profile = current_user.active_profile
    personal_key = profile.encrypt_recovery_pii(pii)
    attempt_events = AttemptsApi::Cacher.new(current_user, user_session).fetch
    if attempt_events.present?
      profile.reencrypt_recovery_attempts_data(attempt_events:, personal_key:)
    end
    profile.proofing_components = (profile.proofing_components || {}).merge(
      'name_of_record_update' => {
        'issuer' => name_update.issuer,
        'occurred_at' => name_update.occurred_at.iso8601,
      },
    )
    profile.save!
    name_update.update!(encrypted_payload: nil)

    UserAlerts::AlertUserAboutNameUpdate.call(current_user)
    analytics.name_update_applied(success: true, issuer: name_update.issuer)
    user_session[:personal_key] = personal_key
    user_session[:name_update_applied] = true
    new_name = [pii.first_name, pii.middle_name, pii.last_name].compact.join(' ')
    flash[:info] = t('users.name_update.updated', name: new_name)
    manage_personal_key_url
  end
end
