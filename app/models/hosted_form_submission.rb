# frozen_string_literal: true

# One person's answers to a form, on their way to the agency.
#
#   started       the person agreed to what the form shares and has the agency's keys
#   submitted     sealed answers are held here until the agency confirms it has them
#   acknowledged  the agency has them and the copy here is gone
#   expired       nobody at the agency picked them up in time and the copy here is gone
#
# Only the sealed columns hold anything about the person, and only the agency can open those.
class HostedFormSubmission < ApplicationRecord
  STARTED = 'started'
  SUBMITTED = 'submitted'
  ACKNOWLEDGED = 'acknowledged'
  EXPIRED = 'expired'
  SENT = [SUBMITTED, ACKNOWLEDGED, EXPIRED].freeze

  belongs_to :hosted_form_version, inverse_of: :submissions
  belongs_to :user, optional: true, inverse_of: :hosted_form_submissions
  has_many :messages,
           class_name: 'HostedFormMessage',
           dependent: :delete_all,
           inverse_of: :submission

  scope :sent, -> { where(status: SENT) }

  delegate :hosted_form, to: :hosted_form_version

  # Names the phone that sent this, in both directions. It is the thumbprint of the key that signed
  # the answers, so nobody else can claim it.
  def device
    SealedEnvelope.thumbprint(device_jwk) if device_jwk
  end

  def key_ids
    agency_keys.pluck('kid')
  end

  # Whether either end can still write to the other.
  def open?
    [SUBMITTED, ACKNOWLEDGED].include?(status)
  end

  def acknowledge!
    update!(status: ACKNOWLEDGED, acknowledged_at: Time.zone.now, **nothing_sealed)
  end

  def expire!
    update!(status: EXPIRED, expired_at: Time.zone.now, **nothing_sealed)
  end

  private

  def nothing_sealed
    { envelopes: nil, identity_envelopes: nil }
  end
end
