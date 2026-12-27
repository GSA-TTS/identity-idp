# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      module Responses
        # Applies the same rules as the legacy response. RiskOS's own decision is only logged.
        class KycResponse < Proofing::Socure::IdPlus::Responses::KycResponse
          # Verify Plus also returns what Socure knows about the matched person, such as their SSN,
          # birth date and past addresses. Nothing outside these fields may be read, so that it is
          # never stored or logged.
          READABLE_FIELDS = %w[fieldValidations reasonCodes socureId sourceAttribution].freeze

          # @param [Evaluation] evaluation
          # @param [Enrichment] check
          def initialize(evaluation:, check:)
            super(check)
            @evaluation = evaluation
          end

          # @return [Hash]
          def socure_riskos
            evaluation.analytics_attributes
          end

          private

          attr_reader :evaluation

          def kyc(*fields)
            result = http_response.body['kyc'] || http_response.body['kycPlus']
            raise Error, 'No kyc or kycPlus section on response' unless result
            result.slice(*READABLE_FIELDS).dig(*fields)
          end
        end
      end
    end
  end
end
