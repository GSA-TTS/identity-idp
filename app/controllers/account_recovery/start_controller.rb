# frozen_string_literal: true

module AccountRecovery
  class StartController < ApplicationController
    include TwoFactorAuthenticatable

    before_action :reconcile_lapsed_request
    before_action :redirect_pending_request
    before_action :confirm_eligible_for_account_recovery

    def show
      analytics.account_recovery_options_visit
      @waiting_period_interval = AccountRecovery::TimeIntervals.wait_period_interval
    end

    def create
      return handle_rate_limited if account_recovery_rate_limiter.limited?

      account_recovery_rate_limiter.increment!

      request_creator = AccountRecovery::CreateRequest.new(user: current_user)
      result = request_creator.call

      analytics.account_recovery_request(**result.to_h)

      if result.success?
        flash[:email] = current_user.last_sign_in_email_address.email
        flash[:account_recovery_resend_token] =
          AccountRecovery::ResendRequestNotice.signed_id_for(request_creator.account_recovery_request)
        redirect_to account_recovery_confirm_request_url
      else
        flash[:error] = t('errors.general')
        redirect_to login_two_factor_options_url
      end
    end

    private

    def redirect_pending_request
      return unless AccountRecoveryRequest.active_for_user(current_user)&.awaiting_link_redemption?

      redirect_to login_two_factor_options_url
    end

    def confirm_eligible_for_account_recovery
      eligible = AccountRecovery::EligibilityPolicy.new(user: current_user).eligible?

      analytics.account_recovery_eligibility_evaluated(eligible:)

      return if eligible

      flash[:error] = t('account_recovery.start.unavailable')
      redirect_to login_two_factor_options_url
    end

    def handle_rate_limited
      analytics.account_recovery_request(
        success: false,
        rate_limited: true,
      )

      flash[:error] = t('account_recovery.start.rate_limited')
      redirect_to account_recovery_start_url
    end

    def account_recovery_rate_limiter
      @account_recovery_rate_limiter ||= RateLimiter.new(
        user: current_user,
        rate_limit_type: :account_recovery_request,
      )
    end
  end
end
