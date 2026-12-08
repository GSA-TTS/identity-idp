# frozen_string_literal: true

class SecurityEvent < ApplicationRecord
  AUTHORIZATION_FRAUD_DETECTED = 'https://schemas.login.gov/secevent/risc/event-type/authorization-fraud-detected'
  IDENTITY_FRAUD_DETECTED = 'https://schemas.login.gov/secevent/risc/event-type/identity-fraud-detected'
  # An allowed agency changed the person's name of record. Carries the new name, so it is accepted
  # only when name_update_from_agency_enabled is on and the issuer is in
  # name_update_allowed_issuers. See PendingNameUpdate.
  NAME_OF_RECORD_CHANGED = 'https://schemas.login.gov/secevent/risc/event-type/name-of-record-changed'

  EVENT_TYPES = [
    AUTHORIZATION_FRAUD_DETECTED,
    IDENTITY_FRAUD_DETECTED,
    NAME_OF_RECORD_CHANGED,
  ].freeze

  belongs_to :user
end
