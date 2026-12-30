# frozen_string_literal: true

module Proofing
  module Socure
    # Base class for a failed call to Socure, on either the legacy APIs or RiskOS.
    class Error < StandardError; end
  end
end
