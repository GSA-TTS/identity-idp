# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      module Proofers
        # Keeps the legacy proofer's vendor name, rules and results. Only the request is different.
        class KycProofer < Proofing::Socure::IdPlus::Proofers::KycProofer
          private

          def socure_api
            ApiSelector::RISKOS
          end

          def socure_riskos_from_error(err)
            err.evaluation.analytics_attributes if err.is_a?(CheckFailedError)
          end

          def request(input)
            @request ||= Requests::KycRequest.new(config:, input:)
          end
        end
      end
    end
  end
end
