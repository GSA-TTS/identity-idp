# frozen_string_literal: true

module SignUp
  class EmailsController < ApplicationController
    include UnconfirmedUserConcern

    def show
      if email_code.pending?
        session.delete(:email)
        session.delete(:terms_accepted)
        render_email_code_page
      elsif session[:email].blank?
        redirect_to sign_up_email_url
      else
        render_page(
          email: session.delete(:email),
          terms_accepted: session.delete(:terms_accepted),
        )
      end
    end

    def create
      return redirect_to(sign_up_email_url) if !email_code.pending?

      result = email_code_form.submit(code: submitted_code)
      analytics.sign_up_email_code_submitted(**result)
      if email_code_form.rate_limited?
        analytics.rate_limit_reached(limiter_type: :sign_up_email_code)
      end

      if result.success?
        confirm_email_address
      else
        render_email_code_page
      end
    end

    private

    def confirm_email_address
      @email_address = email_code.email_address
      @user = @email_address&.user
      email_code.clear
      return process_already_confirmed_user if @user&.confirmed?

      log_email_confirmation(confirmation_method: :code, same_browser: true)
      if email_confirmation_token_validator_result.success?
        process_successful_confirmation(@email_address.confirmation_token)
      else
        process_unsuccessful_confirmation
      end
    end

    def render_email_code_page
      email_code_form
      render_page(email: email_code.email, terms_accepted: email_code.terms_accepted)
    end

    def render_page(email:, terms_accepted:)
      @resend_confirmation = params[:resend].present?
      @resend_email_confirmation_form = ResendEmailConfirmationForm.new(email:, terms_accepted:)
      render :show, locals: { email: }
    end

    def email_code
      @email_code ||= SignUpEmailCode.new(session)
    end

    def email_code_form
      @email_code_form ||= SignUpEmailCodeForm.new(email_code:)
    end

    def submitted_code
      params.permit(sign_up_email_code_form: [:code]).dig(:sign_up_email_code_form, :code)
    end
  end
end
