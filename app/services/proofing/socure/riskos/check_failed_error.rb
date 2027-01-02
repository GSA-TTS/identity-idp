# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # RiskOS returned an evaluation, but a check in it failed or is missing.
      class CheckFailedError < Error
        # @return [Evaluation] its analytics_attributes are safe to log
        attr_reader :evaluation

        # @param [String] name of the check, for when there is no error message
        # @param [Evaluation] evaluation
        # @param [Enrichment, nil] enrichment the failed check. nil when it is missing.
        def initialize(name, evaluation:, enrichment:)
          @evaluation = evaluation
          @enrichment = enrichment
          message = enrichment&.error_message || "No #{name} result in evaluation"
          super(check_status ? "#{message} (#{check_status})" : message)
        end

        # @return [Integer, nil] the check's own status. The request itself succeeded.
        def check_status
          enrichment&.status
        end

        # @return [String, nil] Socure's ID for the failed check
        def reference_id
          enrichment&.reference_id
        end

        private

        attr_reader :enrichment
      end
    end
  end
end
