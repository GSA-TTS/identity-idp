# frozen_string_literal: true

module Idv
  class ForgotPasswordController < ApplicationController
    include Idv::AvailabilityConcern
    include IdvSessionConcern

    before_action :confirm_two_factor_authenticated
    before_action :confirm_idv_needed
    before_action :confirm_email_address_for_link

    def new
      analytics.idv_forgot_password
    end

    def update
      analytics.idv_forgot_password_confirmed
      request_id = sp_session[:request_id]
      email = current_user.last_sign_in_email_address.email
      reset_password(email, request_id)
    end

    private

    # An account made from an ID in the native app can have no email address to send a link to. The
    # person is signed in, so they set a new password on the page that changes it instead.
    # Users::PasswordsController then sends them back to enter it.
    def confirm_email_address_for_link
      return if current_user.last_sign_in_email_address

      user_session[:creating_password_for_idv] = true
      redirect_to manage_password_url
    end

    def reset_password(email, request_id)
      sign_out
      RequestPasswordReset.new(
        email:,
        request_id:,
        analytics:,
        attempts_api_tracker:,
      ).perform
      # The user/email is always found so...
      session[:email] = email
      redirect_to forgot_password_url(request_id: request_id)
    end
  end
end
