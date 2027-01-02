# frozen_string_literal: true

# Deletes requests to act for someone that nobody approved in time. Each holds a name.
class DeleteUnansweredRepresentativeRequestsJob < ApplicationJob
  queue_as :low

  def perform(now)
    count = RepresentativeGrant.where(approved_at: nil, expires_at: ...now).in_batches.delete_all

    Analytics.new(user: AnonymousUser.new, request: nil, session: {}, sp: nil)
      .representative_requests_deleted(count:)
  end
end
