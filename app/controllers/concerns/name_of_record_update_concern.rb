# frozen_string_literal: true

# Applies a name of record change an allowed agency sent (SecurityEvent.pending_name_update_for)
# during sign-in, in two steps:
#
# 1. When the password is entered (before MFA), prepare the password copy of the verified PII with
#    the new middle and last name. Only then is the password available. Nothing is saved yet: the
#    prepared copy waits in the session, encrypted with the password like the saved one.
# 2. Once fully authenticated, save it together with a new personal key and its recovery copy, and
#    show the key, as fix_broken_personal_key_url does. So the profile changes completely or not at
#    all, and a password alone can't replace the key. Without a password at sign-in (PIV/CAC), the
#    existing password page asks for it first.
#
# The profile keeps its verified_at and idv_level: no identity verification happened.
module NameOfRecordUpdateConcern
  extend ActiveSupport::Concern

  private

  # Step 1
  # @param [Pii::Attributes] pii the active profile's PII, just decrypted with the password
  def prepare_name_update(password, pii)
    name_update = SecurityEvent.pending_name_update_for(current_user)
    return if name_update.blank? || pii.blank?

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
    user_session[:name_update_password_copy] = {
      'made_from' => name_update_source(name_update, profile),
      'ciphertext' => profile.password_pii_ciphertext(updated_pii, password),
    }
  end

  # Step 2, from after_sign_in_path_for.
  # @return [String, nil] where to send the user next, if a name update needs them
  def name_update_after_sign_in_url
    flash[:error] = t('users.name_update.mismatch') if user_session.delete(:name_update_discarded)
    password_copy = user_session.delete(:name_update_password_copy)
    name_update = SecurityEvent.pending_name_update_for(current_user)
    return if name_update.blank?

    profile = current_user.active_profile
    pii = Pii::Cacher.new(current_user, user_session).fetch(profile.id)
    if pii.present? && password_copy.present? &&
       password_copy['made_from'] == name_update_source(name_update, profile)
      updated_pii = name_update.apply_name_update(pii)
      return name_update_personal_key_url(name_update, updated_pii, password_copy['ciphertext'])
    end

    # Signed in without a password (PIV/CAC), or the change or the profile is not the one that the
    # copy was made from, for example because the change arrived after sign-in or the password
    # changed: ask for it on the existing password page, which runs step 1 and comes back here.
    user_session[:needs_new_personal_key] = true
    capture_password_url
  end

  # Changes whenever the held change or the profile's saved password copy does
  def name_update_source(name_update, profile)
    Digest::SHA256.hexdigest(
      [
        name_update.encrypted_payload,
        profile.encrypted_pii_multi_region,
        profile.encrypted_pii,
      ].join(' '),
    )
  end

  def name_update_personal_key_url(name_update, pii, password_copy)
    profile = current_user.active_profile
    attempt_events = AttemptsApi::Cacher.new(current_user, user_session).fetch
    personal_key = nil
    Profile.transaction do
      profile.assign_password_pii(pii, password_copy)
      personal_key = profile.encrypt_recovery_pii(pii)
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
    end
    Pii::Cacher.new(current_user, user_session).save_decrypted_pii(pii, profile.id)

    UserAlerts::AlertUserAboutNameUpdate.call(current_user)
    analytics.name_update_applied(success: true, issuer: name_update.issuer)
    user_session[:personal_key] = personal_key
    user_session[:name_update_applied] = true
    new_name = [pii.first_name, pii.middle_name, pii.last_name].compact.join(' ')
    flash[:info] = t('users.name_update.updated', name: new_name)
    manage_personal_key_url
  end
end
