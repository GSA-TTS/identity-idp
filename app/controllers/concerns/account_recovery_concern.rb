# frozen_string_literal: true

module AccountRecoveryConcern
  extend ActiveSupport::Concern

  def account_recovery_wait_period
    IdentityConfig.store.account_recovery_wait_period_hours.hours
  end

  def account_recovery_wait_period_interval
    WaitPeriodFormatter.call(account_recovery_wait_period)
  end

  def account_recovery_token_valid_period
    WaitPeriodFormatter.call(IdentityConfig.store.account_recovery_token_valid_for_hours.hours)
  end

  def account_recovery_replacement_mfa_window_interval
    WaitPeriodFormatter.call(AccountRecoveryRequest.replacement_mfa_window)
  end

  def replacement_mfa_pending?
    current_account_recovery_request&.replacement_mfa_pending? || false
  end

  private

  def current_account_recovery_request
    return if current_user.blank? || current_user.is_a?(AnonymousUser)

    @current_account_recovery_requests ||= {}
    recovery_request = @current_account_recovery_requests.fetch(current_user.id) do |user_id|
      @current_account_recovery_requests[user_id] = load_current_account_recovery_request
    end
    recovery_request if recovery_request&.active?
  end

  # A lapsed replacement MFA window is expired before any caller sees the
  # request, so suspended MFA is restored without waiting for the job.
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

  # @return [Boolean] whether the user was redirected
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

  # Whether the recovery this session was replacing MFA for has since expired.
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
      interval: account_recovery_replacement_mfa_window_interval,
    )
    redirect_to new_user_session_url
  end

  def complete_account_recovery_after_enrollment(auth_method:)
    return unless replacement_mfa_pending?

    recovery_request = current_account_recovery_request
    service = AccountRecovery::CompleteReplacementMfa.new(
      account_recovery_request: recovery_request,
    )
    completed = service.call
    raise ActiveRecord::RecordInvalid.new(recovery_request) unless completed

    removed_mfa_method_counts = service.removed_mfa_method_counts
    record_recovery_mfa_removal_events(removed_mfa_method_counts:)
    notify_account_recovery_completed(removed_mfa_method_counts:)

    analytics.account_recovery_completed(
      auth_method:,
      removed_mfa_method_counts:,
      enabled_mfa_methods_count: mfa_context.enabled_mfa_methods_count,
      mfa_method_counts: mfa_context.enabled_two_factor_configuration_counts_hash,
      pii_like_keypaths: [
        [:mfa_method_counts, :phone],
        [:removed_mfa_method_counts, :phone],
      ],
    )

    sign_in(:user, current_user, force: true)
    user_session.delete(:account_recovery_request_id)
    user_session[:account_recovery_completed] = true
  end

  # No disavowal token: the credentials are already gone, and the completion
  # email directs the user to sign in and review instead.
  def record_recovery_mfa_removal_events(removed_mfa_method_counts:)
    removed_mfa_method_counts.each_key do |friendly_name|
      event_type = AccountRecoverySuspendable::REMOVAL_EVENT_TYPES[friendly_name]
      create_user_event(event_type) if event_type
    end
  end

  def notify_account_recovery_completed(removed_mfa_method_counts:)
    removed_mfa_methods = removed_mfa_method_counts.keys.map(&:to_s).sort

    current_user.confirmed_email_addresses.each do |email_address|
      UserMailer.with(user: current_user, email_address: email_address)
        .account_recovery_completed(
          removed_mfa_methods:,
        ).deliver_now_or_later
    end
  end

  # A user who authenticates with an existing method has regained access, so an
  # unredeemed recovery request is cancelled.
  def cancel_account_recovery_request_for_mfa_use(auth_method:)
    return unless UserSessionContext.authentication_context?(context)

    cancellation = AccountRecovery::CancelRequest.new(
      user: current_user,
      reason: AccountRecoveryRequest::CANCEL_REASON_MFA_USED,
    )
    return unless cancellation.call

    analytics.account_recovery_cancelled(
      reason: AccountRecoveryRequest::CANCEL_REASON_MFA_USED,
      recovery_state: cancellation.recovery_state,
      mfa_method: auth_method,
    )
    flash[:success] = t('account_recovery.pending.cancel_success_html', app_name: APP_NAME)
  end

  def next_account_recovery_setup_path
    return confirmation_path if next_setup_choice

    user_session.delete(:account_recovery_completed)
    user_session.delete(:mfa_selections)
    user_session.delete(:next_mfa_selection_choice)
    flash[:success] = t('account_recovery.new_mfa_setup.completed_html')
    after_sign_in_path_for(current_user)
  end

  def reconcile_lapsed_request
    recovery_request = current_account_recovery_request
    return if recovery_request.blank?

    recovery_state = recovery_request.state
    expired = AccountRecovery::ReconcileRequest.new(
      account_recovery_request: recovery_request,
    ).call

    return unless expired

    analytics.account_recovery_expired(recovery_state:)
  end

  def account_recovery_rate_limiter
    @account_recovery_rate_limiter ||= RateLimiter.new(
      user: current_user,
      rate_limit_type: :account_recovery_request,
    )
  end
end
