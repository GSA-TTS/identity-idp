# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # RiskOS did not answer a request with an evaluation. Timeouts are a Proofing::TimeoutError.
      class RequestError < Error
        # The statuses that Socure lists as safe to retry
        RETRYABLE_STATUSES = [408, 409, 423, 429, 502, 503, 504].freeze

        attr_reader :status, :retry_after

        # @param [String] message
        # @param [Integer, nil] status HTTP status. nil when the connection failed.
        # @param [Integer, nil] retry_after seconds that RiskOS asked us to wait
        def initialize(message, status: nil, retry_after: nil)
          @status = status
          @retry_after = retry_after
          super(status ? "#{message} (#{status})" : message)
        end

        # @return [Boolean] whether the same request could work later. Only repeat reads: every POST
        #   starts a new evaluation.
        def retryable?
          status.nil? || RETRYABLE_STATUSES.include?(status)
        end
      end
    end
  end
end
