# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      module Responses
        # Applies the same rules as the legacy response. RiskOS's own decision is only logged.
        class PhoneRiskResponse < Proofing::Socure::IdPlus::Responses::PhoneRiskResponse
          # @param [Evaluation] evaluation
          # @param [Enrichment] check
          # @param [Boolean] bypasses_enabled
          def initialize(evaluation:, check:, bypasses_enabled: false)
            super(check, bypasses_enabled:)
            @evaluation = evaluation
          end

          def socure_riskos
            evaluation.analytics_attributes
          end

          private

          attr_reader :evaluation
        end
      end
    end
  end
end
