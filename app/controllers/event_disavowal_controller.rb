# frozen_string_literal: true

class EventDisavowalController < ApplicationController
  before_action :validate_disavowed_event

  def new
    # Memoize the form for use in the views
    password_reset_from_disavowal_form
    result = FormResponse.new(
      success: true,
      extra: EventDisavowal::BuildDisavowedEventAnalyticsAttributes.call(disavowed_event),
    )
    analytics.event_disavowal(**result)
    @forbidden_passwords = forbidden_passwords
  end

  def create
    result = password_reset_from_disavowal_form.submit(password_reset_params)
    analytics.event_disavowal_password_reset(**result)
    if result.success?
      handle_successful_password_reset
    else
      @forbidden_passwords = forbidden_passwords
      render :new
    end
  end

  private

  def forbidden_passwords
    disavowed_event.user.email_addresses.flat_map do |email_address|
      ForbiddenPasswords.new(email_address.email).call
    end
  end

  def password_reset_from_disavowal_form
    @password_reset_from_disavowal_form ||= EventDisavowal::PasswordResetFromDisavowalForm.new(
      disavowed_event,
    )
  end

  def password_reset_params
    params.require(:event_disavowal_password_reset_from_disavowal_form).permit(
      :password,
      :password_confirmation,
    )
  end

  def validate_disavowed_event
    result = EventDisavowal::ValidateDisavowedEvent.new(disavowed_event).call
    if result.success?
      sign_out
      return
    end

    analytics.event_disavowal_token_invalid(**result)
    flash[:error] = (result.errors[:event] || result.errors.first.last).first
    redirect_to root_url
  end

  def handle_successful_password_reset
    EventDisavowal::DisavowEvent.new(disavowed_event).call
    # Whoever was in the account could have approved someone to act for its owner
    end_representative_grants
    send_password_reset_risc_event
    flash[:info] = t('devise.passwords.updated_not_active') if is_flashing_format?
    redirect_to new_user_session_url
  end

  def end_representative_grants
    person = disavowed_event.user
    RepresentativeGrant.where(person:, ended_at: nil).find_each do |grant|
      grant.end!
      analytics.representative_grant_ended(
        issuer: grant.issuer,
        grant_id: grant.uuid,
        ended_by: 'person',
      )
      create_user_event(:representative_removed, person)
    end
  end

  def send_password_reset_risc_event
    event = PushNotification::PasswordResetEvent.new(user: disavowed_event.user)
    PushNotification::HttpPush.deliver(event)
  end

  def disavowal_token
    @disavowal_token ||= params[:disavowal_token]
  end

  def disavowed_event
    return if disavowal_token.nil?
    @disavowed_event ||= EventDisavowal::FindDisavowedEvent.new(disavowal_token).call
  end
end
