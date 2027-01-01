# frozen_string_literal: true

module TwoFactorAuthentication
  # The computer's side of approving a sign-in from the phone. It shows a number, and waits while
  # the person types it on their phone.
  class SignInApprovalController < ApplicationController
    include TwoFactorAuthenticatable
    include SignInApprovalConcern
    include ActionView::Helpers::DateHelper

    before_action :confirm_user_is_not_suspended
    before_action :confirm_sign_in_approval_allowed

    # Starts a request, or shows the number again if one is waiting
    def show
      if !approval_request&.pending?
        return handle_rate_limited if rate_limiter.limited?
        start_approval_request
      end

      @number = approval_session[:number]
      @minutes = IdentityConfig.store.sign_in_approval_expiration_minutes
    end

    # Signs in if the request was approved. The page submits this by itself once the request ends.
    def create
      if approval_request.nil? || approval_request.pending?
        # Without JavaScript, the person can get here too early.
        flash[:info] = t('two_factor_authentication.sign_in_approval.still_waiting')
        redirect_to login_two_factor_approval_url
      elsif approval_request.expired? || approval_request.cancelled?
        end_approval(message: t('two_factor_authentication.sign_in_approval.expired'))
      else
        verify_approval
      end
    end

    # Chooses another way to sign in
    def destroy
      approval_request&.cancel!
      end_approval
    end

    # Tells the page whether to keep waiting
    def status
      head approval_request&.pending? ? :accepted : :ok
    end

    private

    def confirm_sign_in_approval_allowed
      redirect_to login_two_factor_options_url if !sign_in_approval_allowed?
    end

    def start_approval_request
      rate_limiter.increment!
      @approval_request = SignInApprovalRequest.start!(
        user: current_user,
        device: current_user.devices.find_by(cookie_uuid: cookies[:device]),
        issuer: current_sp&.issuer,
      )
      user_session[:sign_in_approval] = {
        uuid: approval_request.uuid,
        number: approval_request.number,
      }
      alert_phones
      analytics.sign_in_approval_requested(
        recaptcha_annotation: annotate_recaptcha(
          RecaptchaAnnotator::AnnotationReasons::INITIATED_TWO_FACTOR,
        ),
      )
    end

    # Says only that a sign-in waits. The app shows which one, after the phone is unlocked.
    def alert_phones
      AppPush.notify(
        user: current_user,
        kind: 'sign_in_approval',
        id: approval_request.uuid,
        expires_in: IdentityConfig.store.sign_in_approval_expiration_minutes.minutes,
      )
    end

    def verify_approval
      success = approval_request.complete!
      result = FormResponse.new(
        success:,
        errors: success ? {} : { sign_in_approval: [approval_request.status] },
      )
      handle_verification_for_authentication_context(
        result:,
        auth_method: TwoFactorAuthenticatable::AuthMethod::SIGN_IN_APPROVAL,
      )

      if success
        rate_limiter.reset!
        user_session.delete(:sign_in_approval)
        redirect_to after_sign_in_path_for(current_user)
      else
        end_approval(message: refusal_message)
      end
    end

    def refusal_message
      case approval_request.status
      when SignInApprovalRequest::FAILED
        t('two_factor_authentication.sign_in_approval.failed')
      else
        t('two_factor_authentication.sign_in_approval.denied')
      end
    end

    def handle_rate_limited
      analytics.rate_limit_reached(limiter_type: :sign_in_approval_request)
      end_approval(
        message: t(
          'two_factor_authentication.sign_in_approval.rate_limited',
          timeout: distance_of_time_in_words(Time.zone.now, rate_limiter.expires_at),
        ),
      )
    end

    def end_approval(message: nil)
      user_session.delete(:sign_in_approval)
      flash[:error] = message if message
      redirect_to login_two_factor_options_url
    end

    def approval_request
      return @approval_request if defined?(@approval_request)
      @approval_request = current_user.sign_in_approval_requests
        .find_by(uuid: approval_session[:uuid])
    end

    def approval_session
      user_session[:sign_in_approval].to_h.with_indifferent_access
    end

    def rate_limiter
      @rate_limiter ||= RateLimiter.new(
        user: current_user,
        rate_limit_type: :sign_in_approval_request,
      )
    end
  end
end
