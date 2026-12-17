# frozen_string_literal: true

module AccountRecovery
  class ConfirmRequestController < ApplicationController
    def show
      email = flash[:email]
      return redirect_to root_url if email.blank?

      @resend_token = flash[:account_recovery_resend_token]
      resend_messages = flash.to_hash.slice('success', 'error')
      # Signing out discards the flash, so carry the resend result over to this render.
      sign_out
      resend_messages.each { |type, message| flash.now[type] = message }
      render :show, locals: { email: email }
    end
  end
end
