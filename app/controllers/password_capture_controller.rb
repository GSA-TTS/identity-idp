# frozen_string_literal: true

class PasswordCaptureController < ApplicationController
  include Ial2ProfileConcern
  include SiteKeyConcern
  include PasskeyInPlaceOfPasswordConcern
  include TwoFactorAuthenticatableMethods
  include SecureHeadersConcern
  include Idv::HistoricalAttemptsConcern

  before_action :confirm_two_factor_authenticated
  before_action :confirm_anything_to_open
  before_action :apply_secure_headers_override

  helper_method :password_header

  def new
    session[:password_attempts] ||= 0
    return if !passkey_in_place_of_password?

    prepare_passkey_prompt
    render :passkey
  end

  def create
    if passkey_in_place_of_password?
      open_with_passkey
    elsif current_user.valid_password?(password)
      user_session.delete(:needs_new_personal_key)
      handle_valid_password
    else
      handle_invalid_password
    end
  end

  private

  def password_header
    if user_session[:needs_new_personal_key]
      t('headings.passwords.confirm_for_personal_key')
    else
      t('headings.passwords.confirm')
    end
  end

  def password
    params.require(:user)[:password]
  end

  # An account with no password and nothing verified has nothing that either would open.
  def confirm_anything_to_open
    return if current_user.password_set? || current_user.active_or_pending_profile
    redirect_to after_sign_in_path_for(current_user)
  end

  def open_with_passkey
    if opened_with_passkey?
      user_session.delete(:needs_new_personal_key)
      redirect_to after_sign_in_path_for(current_user)
    else
      flash[:error] = t('passkey_unlock.open.error')
      redirect_to capture_password_url
    end
  end

  def handle_valid_password
    cache_profiles(password)
    unlock_site_key(password)
    unlock_with_password(password)
    track_site_key_unlock_attempt
    cache_user_proofing_events(password:)
    session[:password_attempts] = 0
    redirect_to after_sign_in_path_for(current_user)
  end

  # Lets Users::PasswordsController stop prompting for a key that the password did not open.
  def track_site_key_unlock_attempt
    if site_key_vault.locked?
      user_session[:site_key_unlock_attempted] = true
    else
      user_session.delete(:site_key_unlock_attempted)
    end
  end

  def handle_invalid_password
    session[:password_attempts] += 1

    if session[:password_attempts] < IdentityConfig.store.password_max_attempts
      flash[:error] = t('errors.confirm_password_incorrect')
      redirect_to capture_password_url
    else
      handle_max_password_attempts_reached
    end
  end

  def handle_max_password_attempts_reached
    analytics.password_max_attempts
    sign_out
    redirect_to root_url, flash: { error: t('errors.max_password_attempts_reached') }
  end
end
