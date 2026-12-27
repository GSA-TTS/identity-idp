# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # A RiskOS request failed, or a check inside a finished evaluation did.
      # Messages come from Socure's fixed error text and never include submitted values.
      class Error < StandardError
        attr_reader :status, :reference_id, :socure_riskos

        # @param [String] message
        # @param [Integer, nil] status HTTP status of the request or of the failed check
        # @param [String, nil] reference_id Socure's ID for the failed check
        # @param [Hash, nil] socure_riskos the evaluation's analytics_attributes, if there was one
        def initialize(message, status: nil, reference_id: nil, socure_riskos: nil)
          @status = status
          @reference_id = reference_id
          @socure_riskos = socure_riskos
          super(status ? "#{message} (#{status})" : message)
        end
      end
    end
  end
end
