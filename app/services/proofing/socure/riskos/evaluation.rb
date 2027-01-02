# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # The result of running one RiskOS workflow.
      #
      # Do not use RiskOS's decision to pass or fail someone. Login.gov applies its own rules to the
      # result of each check, and RiskOS can decide ACCEPT even when a check failed or rejected.
      class Evaluation
        CAPTURE_PROVIDER = 'SocureDocRequest'
        CAPTURE_COMPLETED_STATUS = 'SESSION_COMPLETE'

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

        # @return [Boolean] whether RiskOS finished running the workflow
        def completed?
          body['eval_status'] == 'evaluation_completed'
        end

        # @param [Array<String>] modules any of the Socure modules that count as this check
        # @return [Enrichment] the successful check
        # @raise [CheckFailedError] if the check is missing or failed
        def check!(*modules)
          # A workflow can run the same check in more than one step. The last one is final.
          enrichment = enrichments.reverse.find { |item| item.modules.intersect?(modules) }
          require_success!(enrichment, modules.join(' or '))
        end

        # @return [Enrichment] the step that created the link to Socure's Capture App
        # @raise [CheckFailedError] if the link could not be created
        def capture_request!
          require_success!(capture_request, 'document request')
        end

        # Always check this before using a document verification result. An evaluation can have one
        # even if the user did not finish.
        #
        # @return [Boolean] whether the user finished capturing their document
        def capture_completed?
          capture_status == CAPTURE_COMPLETED_STATUS
        end

        # @return [String, nil] such as SESSION_EXPIRED. nil until the capture ends.
        def capture_status
          capture_request&.body&.dig('status')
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

        def capture_request
          enrichments.reverse.find { |item| item.provider == CAPTURE_PROVIDER }
        end

        def require_success!(enrichment, name)
          return enrichment if enrichment&.success?

          raise CheckFailedError.new(name, evaluation: self, enrichment:)
        end
      end
    end
  end
end
