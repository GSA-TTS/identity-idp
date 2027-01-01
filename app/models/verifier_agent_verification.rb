# frozen_string_literal: true

# One in-person verification an agent runs for a person in front of them. It
# records who, where, when and what kind of document, never what the document
# says: the document's data waits in encrypted Redis (VerifierAgents::Evidence)
# until the person adds their Social Security number and proofing starts.
class VerifierAgentVerification < ApplicationRecord
  include NonNullUuid

  STATUSES = %w[
    awaiting_consent
    consented
    evidence_verified
    awaiting_subject
    proofing
    verified
    failed
    expired
    cancelled
  ].freeze
  OPEN_STATUSES = %w[awaiting_consent consented evidence_verified awaiting_subject].freeze
  ATTESTATION_STATEMENTS = %w[in_person_v1].freeze

  # The IAL2 pathway of NIST SP 800-63A-4 section 4.2.6 this verification
  # follows, which that section requires the CSP to record: the non-biometric
  # pathway (4.2.6.1), a person comparing the applicant's face with the
  # evidence's portrait. The agent and the person are in the same place, so
  # the attendance is on-site; the remote attended and asynchronous options
  # of 4.2.6.1 are not offered (asynchronous would also require PAD and
  # document presence checks).
  VERIFICATION_PATHWAY = 'non_biometric'
  COMPARISON_METHOD = 'visual_comparison_by_agent'
  ATTENDANCE = 'on_site'

  # Reasons an agent may flag a verification as possible fraud (63A-4
  # on-site attended: a way to safely flag events for potential fraud).
  FRAUD_FLAG_REASONS = %w[
    face_mismatch
    document_tampered
    coercion_suspected
    impersonation_suspected
    other
  ].freeze

  STOPPED_FOR_REVIEW = 'stopped_for_review'

  belongs_to :verifier_agent
  belongs_to :agent_user, class_name: 'User'
  belongs_to :subject_user, class_name: 'User', optional: true
  belongs_to :document_capture_session, optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :location_id, :expires_at, presence: true

  # However it ends, including by timing out or by a change to the roster
  after_update_commit :discard_held_evidence, unless: :open?

  scope :open, -> { where(status: OPEN_STATUSES) }

  def self.for_consent_code(code)
    return nil if !code.is_a?(String) || code.blank?
    find_by(consent_code_fingerprint: fingerprint(code))
  end

  def self.fingerprint(code)
    Pii::Fingerprinter.fingerprint("verifier_agent_consent:#{code.to_s.upcase.delete('^A-Z0-9')}")
  end

  def open?
    OPEN_STATUSES.include?(status)
  end

  def timed_out?
    open? && expires_at.past?
  end

  def consent_open?
    status == 'awaiting_consent' && consent_expires_at&.future?
  end

  # The status the agent's app is told, after settling any time-out and the
  # outcome of proofing.
  def current_status
    expire! if timed_out?
    settle_proofing! if status == 'proofing'
    status
  end

  def expire!
    update!(status: 'expired', completed_at: Time.zone.now, consent_code_fingerprint: nil)
  end

  def flag_fraud!(reason)
    update!(
      status: 'cancelled',
      fraud_flagged_at: Time.zone.now,
      fraud_flag_reason: reason,
      completed_at: Time.zone.now,
      consent_code_fingerprint: nil,
    )
  end

  # Ends a verification that VerifierAgents::RiskSignals stopped. Neither phone
  # is told why: the signals are on the row and in analytics, for the reviewer.
  def stop_for_review!
    update!(
      status: 'failed',
      failure_reason: STOPPED_FOR_REVIEW,
      completed_at: Time.zone.now,
      consent_code_fingerprint: nil,
    )
  end

  def stopped_for_review?
    failure_reason == STOPPED_FOR_REVIEW
  end

  def cancel!
    update!(status: 'cancelled', completed_at: Time.zone.now, consent_code_fingerprint: nil)
  end

  def proofing_result
    document_capture_session&.load_agent_proofed_user
  end

  def document_summary
    return nil if document_type.blank?
    { type: document_type, issuer: document_issuer, expires_on: document_expires_on&.iso8601 }
      .compact
  end

  def result_summary
    return nil unless %w[verified failed].include?(status)
    {
      success: status == 'verified',
      reason: stopped_for_review? ? 'not_verified' : failure_reason,
    }
  end

  private

  def discard_held_evidence
    VerifierAgents::HeldEvidence.discard(self)
  end

  def settle_proofing!
    result = proofing_result
    return if result.nil?
    update!(
      status: result.success ? 'verified' : 'failed',
      failure_reason: result.success ? nil : result.reason,
      completed_at: Time.zone.now,
    )
  end
end
