# frozen_string_literal: true

# Deletes name of record changes agencies sent that the user never confirmed before they expired.
# The new name is PII held only under KMS (PendingNameUpdate), so it shouldn't outlive its window.
class ExpirePendingNameUpdatesJob < ApplicationJob
  queue_as :low

  def perform(now)
    count = PendingNameUpdate.where(expires_at: ..now).delete_all
    analytics.name_update_expired(count:) if count.positive?
    count
  end

  private

  def analytics
    @analytics ||= Analytics.new(
      user: AnonymousUser.new,
      request: nil,
      sp: nil,
      session: {},
    )
  end
end
