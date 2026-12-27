# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # The result of running one RiskOS workflow.
      #
      # Do not use RiskOS's decision to pass or fail someone. Login.gov applies its own rules to the
      # result of each check, and RiskOS can decide ACCEPT even when a check failed or rejected.
      class Evaluation
        # @param [Hash] body parsed response from the Evaluation API
        def initialize(body)
          @body = body
        end

        def eval_id
          body['eval_id']
        end

        # @return [Boolean] whether the evaluation is waiting for the user, such as for DocV capture
        def paused?
          body['eval_status'] == 'evaluation_paused'
        end

        # @param [Array<String>] modules any of the Socure modules that count as this check
        # @return [Enrichment] the successful check
        # @raise [Error] if the check is missing or failed
        def check!(*modules)
          enrichment = enrichments.reverse.find { |item| item.modules.intersect?(modules) }
          return enrichment if enrichment&.success?

          raise Error.new(
            enrichment&.error_message || "No #{modules.join(' or ')} result in evaluation",
            status: enrichment&.status,
            reference_id: enrichment&.reference_id,
            socure_riskos: analytics_attributes,
          )
        end

        # @return [Array<Enrichment>]
        def enrichments
          @enrichments ||= Array(body['data_enrichments']).map { |item| Enrichment.new(item) }
        end

        # @return [Hash] values to log alongside Login.gov's own decision. Contains no PII.
        def analytics_attributes
          {
            eval_id:,
            workflow: body['workflow'],
            workflow_version: body['workflow_version'],
            decision: body['decision'],
            tags: body['tags'],
          }
        end

        private

        attr_reader :body
      end
    end
  end
end
