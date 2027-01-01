# frozen_string_literal: true

# Deletes sign-in approval requests a day after they expire. They say where and when people signed
# in, and nothing needs them by then.
class DeleteExpiredSignInApprovalRequestsJob < ApplicationJob
  queue_as :low

  def perform(now)
    deleted_count = SignInApprovalRequest
      .where(expires_at: ...(now - SignInApprovalRequest::RETENTION))
      .in_batches
      .delete_all

    analytics.sign_in_approval_requests_deleted(deleted_count:)
  end

  private

  def analytics
    Analytics.new(user: AnonymousUser.new, request: nil, session: {}, sp: nil)
  end
end
