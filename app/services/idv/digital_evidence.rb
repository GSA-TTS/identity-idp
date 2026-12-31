# frozen_string_literal: true

module Idv
  # Evidence of an ID that this server verified itself from a signed
  # credential, in place of photos a document vendor checked: an ID from a
  # phone's wallet, verified against its issuer's certificate, or a passport
  # chip read, verified against its country's signing certificate.
  module DigitalEvidence
    MDL_WALLET = 'mdl_wallet'
    PASSPORT_CHIP = 'passport_chip'
    TYPES = [MDL_WALLET, PASSPORT_CHIP].freeze

    module_function

    def enabled?
      IdentityConfig.store.idv_digital_evidence_enabled
    end

    # @param [DocumentCaptureSessionResult, nil] result
    # @return [String, nil] The kind of digital evidence a successful result came from,
    #   when the digital evidence path is on
    def type_of(result)
      return if !enabled? || !result&.success?
      type = result.digital_evidence.to_s
      type if TYPES.include?(type)
    end
  end
end
