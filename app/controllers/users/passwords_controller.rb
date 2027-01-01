# frozen_string_literal: true

module Users
  class PasswordsController < ApplicationController
    include ReauthenticationRequiredConcern
    include SiteKeyConcern

    before_action :confirm_two_factor_authenticated
    before_action :capture_password_if_pii_or_site_key_locked
    before_action :confirm_recently_authenticated_2fa

    def edit
      @update_password_presenter = UpdatePasswordPresenter.new(
        user: current_user,
        required_password_change: required_password_change?,
      )
      analytics.edit_password_visit(required_password_change: required_password_change?)
      @update_user_password_form = UpdateUserPasswordForm.new(user: current_user)
    end

    def update
      @update_user_password_form = UpdateUserPasswordForm.new(
        user: current_user,
        user_session: user_session,
        required_password_change: required_password_change?,
        analytics:,
      )

      result = @update_user_password_form.submit(user_password_params)
      attempts_api_tracker.logged_in_password_change(
        success: result.success?,
        failure_reason: attempts_api_tracker.parse_failure_reason(result),
      )

      analytics.password_changed(**result)

      if result.success?
        handle_valid_password
      else
        handle_invalid_password
      end
    end

    private

    def capture_password_if_pii_or_site_key_locked
      return unless pii_locked? || prompt_for_site_key_unlock?

      user_session[:stored_location] = request.url
      redirect_to capture_password_url
    end

    # Changing the password while the key is locked loses the key, so keep prompting until the
    # person has entered their password. PasswordCaptureController sets the flag when the key stays
    # locked even then, so that a key that cannot be opened does not block the change.
    def prompt_for_site_key_unlock?
      site_key_vault.locked? && !user_session[:site_key_unlock_attempted]
    end

    # A pending profile counts too. Changing the password without its PII deactivates it, and the
    # person has to verify their identity again.
    def pii_locked?
      current_user.active_or_pending_profile.present? &&
        !Pii::Cacher.new(current_user, user_session).exists_in_session?
    end

    def required_password_change?
      session[:redirect_to_change_password] == true
    end

    def handle_valid_password
      send_password_reset_risc_event
      create_event_and_notify_user_about_password_change
      # Changing the password hash terminates the warden session, and bypass_sign_in ensures
      # that the user remains authenticated.
      bypass_sign_in current_user

      # Clear the flag for required password change if it was set.
      session.delete(:redirect_to_change_password) if required_password_change?
      user_session.delete(:site_key_unlock_attempted)

      flash[:success] = t('notices.password_changed')

      redirect_to post_update_user_password_path
    end

    def handle_invalid_password
      # If the form is submitted with a password that's too short (based on
      # our Devise config) but that zxcvbn treats as strong enough, then we
      # need to provide our custom forbidden passwords data that zxcvbn needs,
      # otherwise the JS will throw an exception and the password strength
      # meter will not appear.
      @update_password_presenter = UpdatePasswordPresenter.new(
        user: current_user,
        required_password_change: required_password_change?,
      )
      render :edit
    end

    def send_password_reset_risc_event
      event = PushNotification::PasswordResetEvent.new(user: current_user)
      PushNotification::HttpPush.deliver(event)
    end

    def create_event_and_notify_user_about_password_change
      _event, disavowal_token = create_user_event_with_disavowal(:password_changed)
      UserAlerts::AlertUserAboutPasswordChange.call(current_user, disavowal_token)
    end

    def user_password_params
      params.require(:update_user_password_form).permit(:password, :password_confirmation)
    end

    def post_update_user_password_path
      if @update_user_password_form.personal_key.present?
        user_session[:personal_key] = @update_user_password_form.personal_key
        manage_personal_key_url
      elsif user_session.delete(:creating_password_for_idv)
        idv_enter_password_url
      else
        account_path
      end
    end
  end
end
