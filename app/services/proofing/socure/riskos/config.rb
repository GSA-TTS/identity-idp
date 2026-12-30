# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # What a RiskOS request needs to know about the user. Unlike IdPlus::Config, it has no API
      # key, URL or timeout, because the client reads those itself.
      Config = RedactedStruct.new(
        :user_uuid,
        :user_email,
        :bypasses_enabled,
        keyword_init: true,
        allowed_members: [:bypasses_enabled],
      ).freeze
    end
  end
end
