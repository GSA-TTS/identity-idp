# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # One step of an evaluation that called a Socure product. Its body is what the legacy
      # ID+/DocV API returns for the same product, so legacy response parsers can read it.
      class Enrichment
        SUCCESS_STATUS = 200

        # @param [Hash] attributes an entry of the evaluation's data_enrichments
        def initialize(attributes)
          @attributes = attributes
        end

        def provider
          attributes['enrichment_provider']
        end

        # @return [Array<String>] Socure modules this step ran, such as "phonerisk"
        def modules
          Array(attributes.dig('request', 'modules'))
        end

        def success?
          status == SUCCESS_STATUS && attributes['response'].present?
        end

        def status
          attributes['status_code']
        end

        # HACK: The legacy response parsers take this object in place of a Faraday::Response. That
        # only works because #body is the only method they call on it.
        #
        # @return [Hash]
        def body
          return attributes['response'] || {} if success?
          failure_body
        end

        def reference_id
          body['referenceId']
        end

        def error_message
          body['msg'] || attributes['error_message'] || 'Check did not complete'
        end

        private

        attr_reader :attributes

        # RiskOS puts a failed check's body in response.response as a JSON string.
        def failure_body
          parsed = JSON.parse(attributes.dig('response', 'response').to_s)
          parsed.is_a?(Hash) ? parsed : {}
        rescue JSON::ParserError
          {}
        end
      end
    end
  end
end
