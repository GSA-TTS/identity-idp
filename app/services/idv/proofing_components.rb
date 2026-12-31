# frozen_string_literal: true

module Idv
  class ProofingComponents
    def initialize(idv_session:)
      @idv_session = idv_session
    end

    def agent_proofed
      idv_session.agent_proofed
    end

    def document_capture_session_uuid
      idv_session.document_capture_session&.uuid
    end

    def document_check
      if idv_session.ipp_state_id_complete? || idv_session.ipp_aamva_pending_state_id_pii.present?
        Idp::Constants::Vendors::USPS
      elsif idv_session.remote_document_capture_complete? || idv_session.inherited_proofed?
        idv_session.document_capture_session&.doc_auth_vendor
      end
    end

    def document_type_received
      if proofing_agent_without_pii_from_doc?
        return idv_session.applicant&.[](:document_type_received)
      end

      idv_session.pii_from_doc&.document_type_received
    end

    # Which signed credential the server verified in place of document photos:
    # 'mdl_wallet' or 'passport_chip'. Recorded only with idv_digital_evidence_enabled.
    def digital_evidence
      idv_session.digital_evidence_type if idv_session.remote_document_capture_complete?
    end

    # The IAL2 verification pathway of NIST SP 800-63A-4 section 4.2.6 the
    # person was verified by, which section 4.2.6 requires to be recorded:
    # digital_evidence or biometric. Recorded for the digital evidence path.
    def verification_pathway
      idv_session.verification_pathway if digital_evidence
    end

    def source_check
      idv_session.source_check_vendor
    end

    def residential_resolution_check
      if idv_session.verify_info_step_complete? || idv_session.agent_proofed
        idv_session.residential_resolution_vendor
      end
    end

    def resolution_check
      if idv_session.verify_info_step_complete? || idv_session.agent_proofed
        idv_session.resolution_vendor
      end
    end

    def national_id_type
      idv_session.national_id_type
    end

    def address_check
      if idv_session.verify_by_mail?
        'gpo_letter'
      elsif idv_session.phone_precheck_successful
        idv_session.phone_precheck_vendor
      else
        idv_session.address_verification_vendor
      end
    end

    def threatmetrix
      if idv_session.threatmetrix_review_status.present?
        FeatureManagement.proofing_device_profiling_collecting_enabled?
      end
    end

    def threatmetrix_review_status
      idv_session.threatmetrix_review_status
    end

    def hybrid_mobile_threatmetrix
      if idv_session.hybrid_mobile_threatmetrix_review_status.present?
        FeatureManagement.proofing_device_hybrid_profiling_collecting_enabled?
      end
    end

    def hybrid_mobile_threatmetrix_review_status
      idv_session.hybrid_mobile_threatmetrix_review_status
    end

    def to_h
      {
        agent_proofed:,
        document_capture_session_uuid:,
        document_check:,
        document_type_received:,
        digital_evidence:,
        verification_pathway:,
        source_check:,
        residential_resolution_check:,
        resolution_check:,
        address_check:,
        national_id_type:,
        threatmetrix:,
        threatmetrix_review_status:,
        hybrid_mobile_threatmetrix:,
        hybrid_mobile_threatmetrix_review_status:,
      }.compact
    end

    private

    attr_reader :idv_session

    def proofing_agent_without_pii_from_doc?
      !!idv_session.agent_proofed && !idv_session.pii_from_doc.present?
    end
  end
end
