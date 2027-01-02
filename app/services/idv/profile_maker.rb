# frozen_string_literal: true

module Idv
  class ProfileMaker
    attr_reader :pii_attributes, :proofing_components

    def initialize(
      applicant:,
      user:,
      user_password:,
      initiating_service_provider: nil,
      unlock_key_vault: nil
    )
      self.pii_attributes = Pii::Attributes.new_from_hash(applicant)
      self.user = user
      self.user_password = user_password
      self.initiating_service_provider = initiating_service_provider
      self.unlock_key_vault = unlock_key_vault
    end

    def save_profile(
      fraud_pending_reason:,
      gpo_verification_needed:,
      in_person_verification_needed:,
      selfie_check_performed:,
      proofing_components:,
      deactivation_reason: nil,
      proofing_agent_requested: false,
      digital_id_facial_match: false,
      digital_evidence: nil
    )
      profile = Profile.new(user:, active: false, deactivation_reason:)
      profile.initiating_service_provider = initiating_service_provider
      profile.deactivate_for_in_person_verification if in_person_verification_needed
      if unlock_key_vault
        profile.encrypt_pii_with_unlock_key(pii_attributes, unlock_key_vault)
      else
        profile.encrypt_pii(pii_attributes, user_password)
      end
      profile.proofing_components = proofing_components
      profile.fraud_pending_reason = fraud_pending_reason

      profile.idv_level = set_idv_level(
        in_person_verification_needed:,
        selfie_check_performed:,
        document_type_received: proofing_components[:document_type_received],
        proofing_agent_requested:,
        digital_id_facial_match:,
        digital_evidence:,
      )

      profile.save!
      profile.deactivate_for_gpo_verification if gpo_verification_needed

      if fraud_pending_reason.present? && !gpo_verification_needed && !in_person_verification_needed
        profile.deactivate_for_fraud_review
      end
      profile
    end

    private

    def set_idv_level(
      in_person_verification_needed:,
      selfie_check_performed:,
      document_type_received:,
      proofing_agent_requested:,
      digital_id_facial_match: false,
      digital_evidence: nil
    )
      if in_person_verification_needed
        if IdentityConfig.store.in_person_proofing_enforce_tmx &&
           FeatureManagement.proofing_device_profiling_decisioning_enabled?
          :in_person
        else
          :legacy_in_person
        end
      elsif digital_id_level?(document_type_received:, digital_id_facial_match:, digital_evidence:)
        :unsupervised_with_digital_id
      elsif selfie_check_performed
        :unsupervised_with_selfie
      elsif proofing_agent_requested
        :proofing_agent
      else
        :legacy_unsupervised
      end
    end

    # An mDL a document vendor read counts as a digital ID, as it always has. One this server
    # verified itself from a wallet is given the digital ID level only when it met the digital
    # evidence pathway (NIST SP 800-63A-4 section 4.2.6.2), which digital_id_facial_match says.
    # A passport chip read gets the selfie level from its selfie (the biometric pathway) and
    # is otherwise treated like any other document.
    def digital_id_level?(document_type_received:, digital_id_facial_match:, digital_evidence:)
      return true if digital_id_facial_match
      return false if digital_evidence.present?
      Idp::Constants::DocumentTypes::DIGITAL_ID_TYPES.include?(document_type_received)
    end

    attr_accessor(
      :user,
      :user_password,
      :phone_confirmed,
      :initiating_service_provider,
      :unlock_key_vault,
    )
    attr_writer :pii_attributes
  end
end
