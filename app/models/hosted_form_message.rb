# frozen_string_literal: true

# Something the agency wrote to a person about what they sent, or what the person wrote back. It is
# sealed to whoever it is for and held only until they have it. Whether it is a question, a decision
# or something else is sealed inside, so nobody can tell from here.
#
# What an agency sends is sealed to the person's phone, so it couldn't read its own words back. It
# can send copies sealed to its own keys along with it, to be held until it has saved them.
class HostedFormMessage < ApplicationRecord
  AGENCY = 'agency'
  PERSON = 'person'

  belongs_to :submission,
             class_name: 'HostedFormSubmission',
             foreign_key: :hosted_form_submission_id,
             inverse_of: :messages

  validates :sender, inclusion: { in: [AGENCY, PERSON] }

  scope :from_agency, -> { where(sender: AGENCY) }
  scope :from_person, -> { where(sender: PERSON) }
  scope :waiting, -> { where(collected_at: nil, expired_at: nil) }

  def collect!
    update!(collected_at: Time.zone.now, envelopes: nil) unless collected_at
  end

  # Nobody collected it in time.
  def expire!
    update!(expired_at: Time.zone.now, envelopes: nil)
  end

  def waiting?
    collected_at.nil? && expired_at.nil?
  end

  def drop_copies!
    update!(copies: nil) if copies
  end

  # The agency has saved this, whoever wrote it.
  def saved_by_agency!
    sender == AGENCY ? drop_copies! : collect!
  end
end
