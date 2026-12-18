# frozen_string_literal: true

module Proofing
  module Socure
    # Decides whether a user's Socure call goes to the legacy ID+/DocV APIs or to RiskOS.
    #
    # A user gets RiskOS for a product only when all of these hold:
    #   1. socure_riskos_enabled is true (the main switch);
    #   2. the product's socure_riskos_<product>_enabled switch is true;
    #   3. the SOCURE_API A/B test puts the user in the :riskos bucket.
    # Otherwise the user gets :legacy.
    #
    # Only ask this when a vendor interaction starts. Steps that continue an existing DocV
    # session (webhook, results, images) must use the API that session started with.
    class ApiSelector
      PRODUCTS = %i[docv kyc phone_risk].freeze

      # AbTest discriminators read #uuid from the user. Some callers only have the UUID.
      AbTestUser = Data.define(:uuid)

      class UnknownProductError < StandardError; end

      class << self
        # @param [Symbol] product one of PRODUCTS
        # @param [String, nil] user_uuid
        # @return [Symbol] :riskos or :legacy
        def api_for(product:, user_uuid:)
          riskos?(product:, user_uuid:) ? :riskos : :legacy
        end

        # @param [Symbol] product one of PRODUCTS
        # @param [String, nil] user_uuid
        # @return [Boolean]
        def riskos?(product:, user_uuid:)
          raise UnknownProductError, "Unknown Socure product: #{product.inspect}" unless
            PRODUCTS.include?(product)

          return false unless IdentityConfig.store.socure_riskos_enabled
          return false unless product_enabled?(product)
          return false if user_uuid.blank?

          AbTests::SOCURE_API.bucket(
            request: nil,
            service_provider: nil,
            session: nil,
            user: AbTestUser.new(uuid: user_uuid),
            user_session: nil,
          ) == :riskos
        end

        private

        def product_enabled?(product)
          IdentityConfig.store.public_send(:"socure_riskos_#{product}_enabled")
        end
      end
    end
  end
end
