# frozen_string_literal: true

module Idv
  # Evidence of an ID that this server verified itself from a signed
  # credential, in place of photos a document vendor checked: an ID from a
  # phone's wallet, verified against its issuer's certificate, or a passport
  # chip read, verified against its country's signing certificate.
  #
  # Which IAL2 verification pathway of NIST SP 800-63A-4 (section 4.2.6) each
  # kind of evidence uses is decided here:
  #
  # - A state's mDL from a wallet: the digital evidence pathway (4.2.6.2), with
  #   no selfie. The wallet's device key signs the response for this request,
  #   which the wallet does only after the person unlocks it on the phone: the
  #   "local activation factor". Only with digital_id_satisfies_facial_match.
  # - A passport chip read: the biometric pathway (4.2.6.3), a selfie compared
  #   with the chip's photo. Reading a chip shows possession of the passport,
  #   with no activation factor, so a chip read is never enough alone.
  # - An ID a wallet platform made from a passport: its issuer is the platform,
  #   not a state, so it is not the mDL NIST lists as SUPERIOR. Refused unless
  #   its issuer is named in digital_id_platform_id_issuers.
  module DigitalEvidence
    MDL_WALLET = 'mdl_wallet'
    PLATFORM_WALLET_ID = 'platform_wallet_id'
    PASSPORT_CHIP = 'passport_chip'
    WALLET_TYPES = [MDL_WALLET, PLATFORM_WALLET_ID].freeze
    TYPES = [*WALLET_TYPES, PASSPORT_CHIP].freeze

    # The IAL2 verification pathways of SP 800-63A-4 section 4.2.6, as recorded
    # in proofing components. A visual comparison by a person (non_biometric,
    # 4.2.6.1) is the proofing agent's route, not this one.
    DIGITAL_EVIDENCE_PATHWAY = 'digital_evidence'
    BIOMETRIC_PATHWAY = 'biometric'
    NON_BIOMETRIC_PATHWAY = 'non_biometric'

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

    # @param [String, nil] doc_type The document type the wallet presented
    # @return [String] mdl_wallet for a state's mDL, platform_wallet_id for any other
    def wallet_type(doc_type)
      doc_type == DigitalId::Config::STATE_MDL_DOC_TYPE ? MDL_WALLET : PLATFORM_WALLET_ID
    end

    # The pathway by which the evidence verifies the applicant to it, or why it
    # cannot yet. A wallet presentation was already checked for its issuer chain,
    # the security object's validity, the document's expiry and the device
    # signature over this request when it was verified.
    #
    # @param [DocumentCaptureSessionResult, nil] result
    # @return [Array(String, nil)] [pathway, nil], [nil, reason], or [nil, nil] for a
    #   state mDL while the digital evidence pathway is not accepted
    def pathway_for(result)
      type = type_of(result)
      if WALLET_TYPES.include?(type)
        wallet_pathway(result)
      elsif type == PASSPORT_CHIP
        result.selfie_check_passed? ? [BIOMETRIC_PATHWAY, nil] : [nil, 'selfie_required']
      else
        [nil, 'evidence_missing']
      end
    end

    def wallet_pathway(result)
      if !DigitalId::Config.evidence_issuer_accepted?(result.digital_id)
        [nil, 'issuer_not_accepted']
      elsif expiry_missing?(result)
        [nil, 'expiry_missing']
      elsif !IdentityConfig.store.digital_id_satisfies_facial_match
        # Not yet accepted as the digital evidence pathway: the existing level
        # model applies, so the profile is not given a facial match level and a
        # request for facial match is refused.
        [nil, nil]
      else
        [DIGITAL_EVIDENCE_PATHWAY, nil]
      end
    end

    # An expired document is refused when it is verified. One that names no
    # expiry cannot be shown to be unexpired, so it does not reach IAL2.
    def expiry_missing?(result)
      pii = result.pii_from_doc.to_h.with_indifferent_access
      pii[:state_id_expiration].blank? && pii[:passport_expiration].blank?
    end
  end
end
