# frozen_string_literal: true

module Ial2ProfileConcern
  extend ActiveSupport::Concern
  include NameOfRecordUpdateConcern

  def cache_profiles(raw_password)
    pending_profile = current_user.pending_profile
    if pending_profile.present?
      cache_profile_and_handle_errors(raw_password, pending_profile)
    end

    active_profile = current_user.active_profile
    if active_profile.present?
      pii = cache_profile_and_handle_errors(raw_password, active_profile)
      apply_name_update_to_password_copy(raw_password, pii)
    end
  end

  private

  def cache_profile_and_handle_errors(raw_password, profile)
    cacher = Pii::Cacher.new(current_user, user_session, analytics:)
    begin
      cacher.save(raw_password, profile)
    rescue Encryption::EncryptionError => err
      if profile
        profile.deactivate_due_to_encryption_error
        analytics.profile_encryption_invalid(error: err.message)
      end
      nil
    end
  end
end
