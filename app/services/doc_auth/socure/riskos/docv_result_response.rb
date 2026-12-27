# frozen_string_literal: true

module DocAuth
  module Socure
    module Riskos
      # Applies the same rules as the legacy response. RiskOS's own decision is only logged.
      class DocvResultResponse < DocAuth::Socure::Responses::DocvResultResponse
        # @param [Proofing::Socure::Riskos::Evaluation] evaluation a completed capture
        # @param [Proofing::Socure::Riskos::Enrichment] check its document verification result
        # @param [DocumentCaptureSession] document_capture_session
        def initialize(evaluation:, check:, document_capture_session:)
          @evaluation = evaluation
          super(
            http_response: check,
            document_capture_session:,
            passport_requested: document_capture_session.passport_requested?,
          )
        end

        def extra_attributes
          super.merge(socure_riskos: evaluation.analytics_attributes)
        end

        private

        attr_reader :evaluation

        def parsed_response_body
          @parsed_response_body ||= http_response.body.with_indifferent_access
        end
      end
    end
  end
end
