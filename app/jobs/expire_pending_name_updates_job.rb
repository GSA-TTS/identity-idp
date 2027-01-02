# frozen_string_literal: true

# Clears the new name from name of record changes the user never confirmed in time, so the PII
# held under KMS doesn't outlive its window. The security event itself is kept.
class ExpirePendingNameUpdatesJob < ApplicationJob
  queue_as :low

  def perform(now)
    cutoff = now - IdentityConfig.store.name_update_pending_expiration_days.days
    SecurityEvent.pending_name_updates.where(created_at: ...cutoff)
      .update_all(encrypted_payload: nil) # rubocop:disable Rails/SkipsModelValidations
  end
end
