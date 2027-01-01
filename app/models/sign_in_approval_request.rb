# frozen_string_literal: true

# A sign-in on a computer that waits for the person to approve it on their phone.
#
# The computer shows a number and the person types it on the phone, so nobody can approve a sign-in
# whose screen they can't see. NIST SP 800-63B-4 section 3.1.3 requires it: a button to approve, or
# a list of numbers to pick from, isn't enough. The number lasts at most 10 minutes and works once.
class SignInApprovalRequest < ApplicationRecord
  NUMBER_LENGTH = 6

  # How long a request is kept after it expires. It says where and when someone signed in.
  RETENTION = 1.day.freeze

  PENDING = 'pending'
  # Approved on the phone. The computer hasn't used the approval yet.
  APPROVED = 'approved'
  # The computer used the approval to sign in.
  COMPLETED = 'completed'
  DENIED = 'denied'
  # Given up on the computer, or replaced by a newer request.
  CANCELLED = 'cancelled'
  # Ended by too many wrong numbers.
  FAILED = 'failed'

  belongs_to :user
  belongs_to :device, optional: true

  # The number for the computer to show. Only the object that created the request has it. The
  # database has a fingerprint, so nothing that loads the request later can reveal the number.
  attr_accessor :number

  scope :pending, -> { where(status: PENDING, expires_at: Time.zone.now..) }

  # Starts a request, which replaces one the person already has waiting.
  # @return [SignInApprovalRequest]
  def self.start!(user:, device: nil, issuer: nil)
    uuid = SecureRandom.uuid
    number = OtpCodeGenerator.generate_digits(NUMBER_LENGTH)

    user.with_lock do
      find_by(user:, status: PENDING)&.update!(status: CANCELLED)
      create!(
        uuid:,
        number:,
        number_fingerprint: Pii::Fingerprinter.fingerprint("#{uuid}:#{number}"),
        webauthn_challenge: SecureRandom.urlsafe_base64(32),
        user:,
        device:,
        issuer:,
        status: PENDING,
        expires_at: IdentityConfig.store.sign_in_approval_expiration_minutes.minutes.from_now,
      )
    end
  end

  def pending?
    status == PENDING && !expired?
  end

  def cancelled?
    status == CANCELLED
  end

  def expired?
    expires_at < Time.zone.now
  end

  # @return [Integer] how many more times the person can type a number
  def tries_left
    [IdentityConfig.store.sign_in_approval_max_wrong_numbers - wrong_number_count, 0].max
  end

  # @param number [String] what the person typed on the phone
  # @return [Symbol] :approved, :wrong_number, or :not_pending if the request had already ended
  def approve!(number:)
    with_lock do
      if !pending?
        :not_pending
      elsif Pii::Fingerprinter.verify("#{uuid}:#{number}", number_fingerprint)
        update!(status: APPROVED)
        :approved
      else
        count_wrong_number!
        :wrong_number
      end
    end
  end

  # @return [Boolean] whether the request was still waiting
  def deny!
    move!(from: PENDING, to: DENIED)
  end

  # @return [Boolean] whether the request was still waiting
  def cancel!
    move!(from: PENDING, to: CANCELLED)
  end

  # Uses up the approval, so that it signs in one computer once.
  # @return [Boolean] whether there was an unused approval
  def complete!
    move!(from: APPROVED, to: COMPLETED)
  end

  private

  def move!(from:, to:)
    with_lock { status == from && !expired? && update!(status: to) }
  end

  def count_wrong_number!
    self.wrong_number_count += 1
    if wrong_number_count >= IdentityConfig.store.sign_in_approval_max_wrong_numbers
      self.status = FAILED
    end
    save!
  end
end
