# frozen_string_literal: true

module VerifierAgents
  # Signs that an agent and the person they are verifying may be working
  # together, or that the comparison was not really made. NIST SP 800-63A-4
  # section 3.2.1: "CSPs SHALL implement insider threat controls to detect and
  # prevent collusion involving CSP representatives".
  #
  # They are worked out when the person submits their details, before proofing
  # starts, and kept on the verification by name only. Those listed in
  # verifier_agents_blocking_signals stop it; the rest are for review
  # (VerifierAgents::ReviewReport). None is proof of fraud.
  class RiskSignals
    # The two accounts have been used in the same browser or app.
    SHARED_DEVICE = 'shared_device'
    # The person gave a phone number that is on the agent's own account.
    SHARED_PHONE = 'shared_phone'
    # An agent flagged this person's account as possible fraud before.
    PREVIOUSLY_FLAGGED = 'previously_flagged'
    # The agent attested sooner than anyone could compare two faces.
    RAPID_COMPARISON = 'rapid_comparison'

    ALL = [SHARED_DEVICE, SHARED_PHONE, PREVIOUSLY_FLAGGED, RAPID_COMPARISON].freeze

    def initialize(verification:, phone:)
      @verification = verification
      @phone = phone
    end

    def signals
      @signals ||= [
        (SHARED_DEVICE if shared_device?),
        (SHARED_PHONE if shared_phone?),
        (PREVIOUSLY_FLAGGED if previously_flagged?),
        (RAPID_COMPARISON if rapid_comparison?),
      ].compact
    end

    def blocking?
      signals.intersect?(Array(IdentityConfig.store.verifier_agents_blocking_signals))
    end

    private

    attr_reader :verification, :phone

    def shared_device?
      Device.exists?(
        user_id: verification.subject_user_id,
        cookie_uuid: Device.where(user_id: verification.agent_user_id).select(:cookie_uuid),
      )
    end

    def shared_phone?
      given = normalized(phone)
      return false if given.blank?
      verification.agent_user.phone_configurations.any? do |configuration|
        normalized(configuration.phone) == given
      end
    end

    def previously_flagged?
      VerifierAgentVerification
        .where(subject_user_id: verification.subject_user_id)
        .where.not(id: verification.id)
        .where.not(fraud_flagged_at: nil)
        .exists?
    end

    def rapid_comparison?
      return false if verification.attested_at.nil? || verification.evidence_verified_at.nil?
      verification.attested_at - verification.evidence_verified_at <
        IdentityConfig.store.verifier_agents_min_comparison_seconds
    end

    def normalized(value)
      Phonelib.parse(value.to_s, 'US').e164
    end
  end
end
