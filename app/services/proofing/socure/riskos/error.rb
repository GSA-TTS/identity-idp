# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # Something went wrong with RiskOS: see RequestError and CheckFailedError.
      # Messages come from Socure's fixed error text and never include submitted values.
      class Error < Proofing::Socure::Error; end
    end
  end
end
