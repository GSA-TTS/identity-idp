# frozen_string_literal: true

# A phone that one agency can seal messages to. The private key never leaves the phone.
#
# A phone has a different key, and so a different record, for each agency. If two agencies were
# given the same key for a person, they could tell that their separate identifiers are one person.
class AgencyMessageDevice < ApplicationRecord
  MAX_PER_AGENCY = 5

  include NonNullUuid

  belongs_to :user
end
