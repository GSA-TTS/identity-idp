# frozen_string_literal: true

module UnconfirmedUserConcern
  include ActionView::Helpers::DateHelper

  def find_user_with_confirmation_token
    @confirmation_token = params.permit(:confirmation_token)[:confirmation_token]
    @email_address = EmailAddress.find_with_confirmation_token(@confirmation_token)
    @user = @email_address&.user
  end

  def confirm_user_needs_sign_up_confirmation
    return unless @user&.confirmed?
    process_already_confirmed_user
  end

  def process_already_confirmed_user
    track_user_already_confirmed_event
    action_text = t('devise.confirmations.sign_in') unless user_signed_in?
    flash[:error] = t('devise.confirmations.already_confirmed', action: action_text)
    redirect_to user_signed_in? ? account_url : new_user_session_url
  end

  def track_user_already_confirmed_event
    analytics.user_registration_email_confirmation(
      success: false,
      errors: { email: [t('errors.messages.already_confirmed')] },
      user_id: @user.uuid,
    )
    attempts_api_tracker.user_registration_email_confirmed(
      success: false,
      email: @email_address.email,
      failure_reason: { email: [:already_confirmed] },
    )
  end

  def stop_if_invalid_token
    return if email_confirmation_token_validator_result.success?
    process_unsuccessful_confirmation
  end

  def email_confirmation_token_validator_result
    @email_confirmation_token_validator_result ||= email_confirmation_token_validator.submit
  end

  def email_confirmation_token_validator
    @email_confirmation_token_validator ||= begin
      EmailConfirmationTokenValidator.new(email_address: @email_address, current_user:)
    end
  end

  def log_email_confirmation(confirmation_method:, same_browser:)
    result = email_confirmation_token_validator_result
    analytics.user_registration_email_confirmation(**result, confirmation_method:, same_browser:)
    attempts_api_tracker.user_registration_email_confirmed(
      success: result.success?,
      email: @email_address&.email.presence,
      failure_reason: attempts_api_tracker.parse_failure_reason(result),
    )
  end

  def process_successful_confirmation(confirmation_token)
    session.delete(:needs_to_setup_piv_cac_after_sign_in)
    session[:user_confirmation_token] = confirmation_token
    session[:sign_in_flow] ||= :create_account
    SignUpEmailCode.new(session).clear
    redirect_to sign_up_enter_password_url(confirmation_token:)
  end

  def process_valid_confirmation_token
    @confirmation_token = params[:confirmation_token]
    session[:user_confirmation_token] = @confirmation_token
  end

  def process_unsuccessful_confirmation
    @confirmation_token = params[:confirmation_token]
    flash[:error] = unsuccessful_confirmation_error
    redirect_to sign_up_register_url(request_id: params[:_request_id])
  end

  def unsuccessful_confirmation_error
    if email_confirmation_token_validator.confirmation_period_expired?
      t('errors.messages.confirmation_period_expired')
    else
      t('errors.messages.confirmation_invalid_token')
    end
  end
end
