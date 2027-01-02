# frozen_string_literal: true

module Proofing
  module Socure
    # Decides whether a user's Socure call goes to the legacy ID+/DocV APIs or to RiskOS.
    #
    # Each product has its own rollout percentage (socure_riskos_<product>_percent), and
    # socure_riskos_enabled turns RiskOS off for all of them.
    #
    # Only ask this when a vendor interaction starts. Steps that continue an existing DocV
    # session (webhook, results, images) must use the API that session started with.
    class ApiSelector
      # Logged as socure_api: the API that handled a call. This can differ from the user's A/B test
      # group, because users in the RiskOS group still get the legacy API for what RiskOS lacks.
      LEGACY = 'legacy'
      RISKOS = 'riskos'

      AB_TESTS = {
        docv: :SOCURE_API_DOCV,
        kyc: :SOCURE_API_KYC,
        phone_risk: :SOCURE_API_PHONE_RISK,
      }.freeze

      # AbTest discriminators read #uuid from the user. Some callers only have the UUID.
      AbTestUser = Data.define(:uuid)

      class UnknownProductError < StandardError; end

      # @param [Symbol] product one of AB_TESTS' keys
      # @param [String, nil] user_uuid
      # @return [Boolean]
      def self.riskos?(product:, user_uuid:)
        ab_test = AB_TESTS.fetch(product) do
          raise UnknownProductError, "Unknown Socure product: #{product.inspect}"
        end
        return false if user_uuid.blank?

        AbTests.all.fetch(ab_test).bucket(
          request: nil,
          service_provider: nil,
          session: nil,
          user: AbTestUser.new(uuid: user_uuid),
          user_session: nil,
        ) == :riskos
      end
    end
  end
end
