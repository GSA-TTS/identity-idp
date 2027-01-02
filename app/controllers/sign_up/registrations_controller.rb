# frozen_string_literal: true

module SignUp
  class RegistrationsController < ApplicationController
    include ApplicationHelper # for idv_requested?
    include RecaptchaConcern
    include AbTestingConcern

    before_action :confirm_two_factor_authenticated, only: [:destroy_confirm]
    before_action :require_no_authentication
    before_action :redirect_if_idv_requested_and_unavailable
    before_action :allow_csp_recaptcha_src, if: :recaptcha_enabled?, only: [:new, :create]
    after_action :add_recaptcha_resource_hints, if: :recaptcha_enabled?, only: [:new, :create]

    CREATE_ACCOUNT = 'create_account'

    def new
      @register_user_email_form = RegisterUserEmailForm.new(
        analytics:, attempts_api_tracker:,
      )
      analytics.user_registration_enter_email_visit
    end

    def create
      @register_user_email_form = RegisterUserEmailForm.new(
        analytics:, attempts_api_tracker:, email_code_enabled: method(:email_code_enabled?),
      )

      return process_failed_captcha unless recaptcha_form.exempt? || recaptcha_response.success?

      result = @register_user_email_form.submit(permitted_params.merge(request_id:))
      if result.success?
        session.delete(:sign_up_link_email_fingerprint)
        session[:sign_up_email_fingerprint] = @register_user_email_form.email_fingerprint
      end

      analytics.user_registration_email(**result, idv_requested: idv_requested?)
      attempts_api_tracker.user_registration_email_submitted(
        email: permitted_params[:email].presence,
        success: result.success?,
        failure_reason: attempts_api_tracker.parse_failure_reason(result),
      )

      if result.success?
        process_successful_creation
      else
        render :new
      end
    end

    def destroy_confirm; end

    protected

    def require_no_authentication
      return unless current_user
      redirect_to signed_in_url
    end

    def permitted_params
      params.expect(
        user: [:email, :email_language, :terms_accepted, :recaptcha_token, :recaptcha_mock_score],
      )
    end

    def recaptcha_enabled?
      FeatureManagement.account_creation_recaptcha_enabled?
    end

    def recaptcha_response
      @recaptcha_response ||= recaptcha_form.submit(
        recaptcha_token: permitted_params[:recaptcha_token],
      )
    end

    def recaptcha_form
      @recaptcha_form ||= AccountCreationRecaptchaForm.new(**recaptcha_form_args)
    end

    def recaptcha_form_args
      args = {
        analytics:,
        user_agent: request.user_agent,
        user_ip_address: request.remote_ip,
        ja3_fingerprint: cloud_front_header_parser.ja3_fingerprint,
        ja4_fingerprint: cloud_front_header_parser.ja4_fingerprint,
      }
      if IdentityConfig.store.recaptcha_mock_validator
        args.merge(
          form_class: RecaptchaMockForm,
          score: permitted_params[:recaptcha_mock_score].to_f,
        )
      else
        args.merge(form_class: RecaptchaEnterpriseForm)
      end
    end

    def process_failed_captcha
      analytics.account_creation_recaptcha_failed(
        **recaptcha_response,
        success: false,
        valid_captcha_result: recaptcha_response.success?,
        captcha_validation_performed: captcha_validation_performed?,
      )
      redirect_to sign_in_security_check_failed_url
    end

    def process_successful_creation
      user = @register_user_email_form.user
      create_user_event(:account_created, user) unless @register_user_email_form.email_taken?

      resend_confirmation = params[:user][:resend]
      session[:email] = @register_user_email_form.email
      session[:terms_accepted] = @register_user_email_form.terms_accepted
      session[:sign_in_flow] = :create_account
      store_email_code
      redirect_to sign_up_verify_email_url(resend: resend_confirmation)
    end

    # Depends only on the address, so that the page is the same whether or not it has an account
    def email_code_enabled?(email_fingerprint)
      ab_test_bucket(
        :SIGN_UP_EMAIL_CODE,
        user: nil,
        current_session: { sign_up_email_fingerprint: email_fingerprint },
      ) == :email_code
    end

    def store_email_code
      form = @register_user_email_form
      email_code = SignUpEmailCode.new(session)
      return email_code.clear unless email_code_enabled?(form.email_fingerprint)
      # No email was sent, so the last code is still the newest one
      return if form.rate_limited? && email_code.email == form.email

      email_code.store(
        email: form.email,
        terms_accepted: form.terms_accepted,
        code: form.email_code,
        email_address_id: form.email_code_address_id,
      )
    end

    def request_id
      sp_session[:request_id]
    end

    def redirect_if_idv_requested_and_unavailable
      if idv_requested? && !FeatureManagement.idv_available?
        redirect_to idv_unavailable_path(from: CREATE_ACCOUNT)
      end
    end
  end
end
