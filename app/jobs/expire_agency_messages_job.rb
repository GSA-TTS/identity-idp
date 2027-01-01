# frozen_string_literal: true

# Deletes what was sealed in messages that no phone opened in time, and later the record that they
# were sent.
class ExpireAgencyMessagesJob < ApplicationJob
  queue_as :low

  def perform(_now)
    expired = AgencyMessage.where(expires_at: ...Time.zone.now).where.not(envelopes: {})
    # rubocop:disable Rails/SkipsModelValidations
    expired_count = expired.in_batches.update_all(envelopes: {})
    # rubocop:enable Rails/SkipsModelValidations
    deleted_count = AgencyMessage.where(created_at: ...AgencyMessage::RETENTION.ago)
      .in_batches.delete_all

    analytics.agency_messages_expired(expired_count:, deleted_count:)
  end

  private

  def analytics
    Analytics.new(user: AnonymousUser.new, request: nil, session: {}, sp: nil)
  end
end
