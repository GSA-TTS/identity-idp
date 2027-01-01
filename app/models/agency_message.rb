# frozen_string_literal: true

# A message from an agency to one person, sealed to each of their phones. Login.gov can't read it.
class AgencyMessage < ApplicationRecord
  # How long a phone has to fetch a message. Then what was sealed is deleted.
  TIME_TO_LIVE = 7.days.freeze
  # How long the agency can see what became of a message. Then the record of it is deleted.
  RETENTION = 30.days.freeze

  include NonNullUuid

  belongs_to :user

  # What a phone can still fetch and open
  scope :waiting, -> { where(expires_at: Time.zone.now..).where.not(envelopes: {}) }

  # What an agency is told. It isn't told why a message was not delivered, so it can't tell a person
  # who has no phone from one who turned its messages off.
  def state
    if delivered_at
      'delivered'
    elsif envelopes.empty? || expires_at.past?
      'undelivered'
    else
      'sent'
    end
  end

  def deliver!
    update!(delivered_at: delivered_at || Time.zone.now)
  end

  # Deletes what was sealed, for all of the person's phones. That it was opened isn't recorded.
  def open!
    update!(delivered_at: delivered_at || Time.zone.now, envelopes: {})
  end
end
