# frozen_string_literal: true

module VerifierAgents
  # Whether an agent's request came from a phone the agency manages. NIST SP
  # 800-63A-4 defines on-site attended proofing (section 2.1.3) as one where
  # "the physical location and devices are controlled by the CSP", and section
  # 4.2.9 asks for baseline security on every device. The agency's device
  # management (MDM) puts a token in the app's managed configuration, which a
  # phone that is not enrolled does not have, and the app sends it with every
  # agent request.
  #
  # The token is shared by an agency's phones, so it shows that the app was set
  # up by that agency's MDM. It does not identify one phone, or prove what the
  # MDM enforces: that is a term of the agency's agreement.
  module ManagedDevice
    HEADER = 'X-Login-Managed-Device'

    module_function

    def required?
      IdentityConfig.store.verifier_agents_managed_device_required
    end

    # With the check on, a team with no digest is refused, not let through.
    def allowed?(agent:, token:)
      return true if !required?
      return false if agent.nil? || token.blank?
      sent = Digest::SHA256.hexdigest(token.to_s)
      AllowedTeams.managed_device_token_digests(agent.team_uuid).any? do |digest|
        ActiveSupport::SecurityUtils.secure_compare(digest.downcase, sent)
      end
    end
  end
end
