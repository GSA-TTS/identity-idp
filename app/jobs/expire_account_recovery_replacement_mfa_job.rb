# frozen_string_literal: true

# Expires account-preserving MFA recovery requests whose replacement MFA window
# lapsed after password verification, restoring the suspended MFA and emailing
# the user to start again.
class ExpireAccountRecoveryReplacementMfaJob < ApplicationJob
  queue_as :low

  def perform(now)
    expired_count = requests_with_lapsed_windows(now).count do |account_recovery_request|
      AccountRecovery::ExpireReplacementMfaWindow.new(
        account_recovery_request: account_recovery_request,
      ).call(now: now)
    end

    if expired_count.positive?
      analytics.account_recovery_job_mark_replacement_mfa_expired(count: expired_count)
    end
    expired_count
  end

  private

  def requests_with_lapsed_windows(now)
    AccountRecoveryRequest
      .where(state: AccountRecoveryRequest::REPLACEMENT_MFA_WINDOW_STATES)
      .where(password_verified_at: ..(now - AccountRecoveryRequest.replacement_mfa_window))
      .order(password_verified_at: :asc)
  end

  def analytics
    @analytics ||= Analytics.new(
      user: AnonymousUser.new,
      request: nil,
      sp: nil,
      session: {},
    )
  end
end
