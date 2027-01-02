# frozen_string_literal: true

module AccountRecovery
  module RequestConcern
    extend ActiveSupport::Concern

    private

    def replacement_mfa_pending?
      current_account_recovery_request&.replacement_mfa_pending? || false
    end

    def current_account_recovery_request
      return if current_user.blank? || current_user.is_a?(AnonymousUser)

      @current_account_recovery_requests ||= {}
      recovery_request = @current_account_recovery_requests.fetch(current_user.id) do |user_id|
        @current_account_recovery_requests[user_id] = load_current_account_recovery_request
      end
      recovery_request if recovery_request&.active?
    end

    def load_current_account_recovery_request
      recovery_request = AccountRecoveryRequest.active_for_user(current_user)
      expire_lapsed_replacement_mfa_window(recovery_request) if recovery_request.present?
      recovery_request
    end

    def expire_lapsed_replacement_mfa_window(recovery_request)
      recovery_state = recovery_request.state
      expired = AccountRecovery::ExpireReplacementMfaWindow.new(
        account_recovery_request: recovery_request,
      ).call

      analytics.account_recovery_expired(recovery_state:) if expired
    end

    def redirect_to_replacement_mfa_setup_if_pending
      if replacement_mfa_pending?
        redirect_to account_recovery_new_mfa_setup_url
        return true
      end
      return false unless account_recovery_replacement_mfa_expired?

      handle_account_recovery_replacement_mfa_expired
      true
    end

    def track_account_recovery_replacement_mfa_session
      user_session[:account_recovery_request_id] = current_account_recovery_request.id
    end

    def account_recovery_replacement_mfa_expired?
      return false unless user_signed_in?

      request_id = user_session[:account_recovery_request_id]
      request_id.present? && AccountRecoveryRequest.exists?(
        id: request_id,
        user: current_user,
        state: AccountRecoveryRequest::EXPIRED,
        failure_reason: AccountRecoveryRequest::FAILURE_REASON_REPLACEMENT_MFA_NOT_ADDED,
      )
    end

    def handle_account_recovery_replacement_mfa_expired
      sign_out
      flash[:error] = t(
        'account_recovery.new_mfa_setup.expired',
        interval: AccountRecovery::TimeIntervals.replacement_mfa_window_interval,
      )
      redirect_to new_user_session_url
    end

    def reconcile_lapsed_request
      recovery_request = current_account_recovery_request
      return if recovery_request.blank?

      recovery_state = recovery_request.state
      expired = AccountRecovery::ReconcileRequest.new(
        account_recovery_request: recovery_request,
      ).call

      analytics.account_recovery_expired(recovery_state:) if expired
    end
  end
end
