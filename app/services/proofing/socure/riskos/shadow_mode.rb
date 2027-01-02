# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      # Sends a copy of a finished check to RiskOS, to compare the two results. The user already has
      # their result by then, and RiskOS's answer is only logged.
      class ShadowMode
        AB_TESTS = {
          kyc: :SOCURE_RISKOS_SHADOW_KYC,
          phone_risk: :SOCURE_RISKOS_SHADOW_PHONE_RISK,
        }.freeze

        # Never raises an error, since the real check has already finished.
        #
        # @param [Symbol] product one of AB_TESTS' keys
        # @param [String] step "verify_info" or "phone", since the phone can be checked in both
        # @param [User] user
        # @param [Hash] applicant_pii exactly what the real check was sent
        # @param [Hash] real_result what the real check returned
        # @param [Boolean] passed whether the user passed, which a state ID check can also decide
        # @param [String, nil] service_provider_issuer
        def self.compare_later(
          product:,
          step:,
          user:,
          applicant_pii:,
          real_result:,
          passed:,
          service_provider_issuer:
        )
          return unless in_percentage?(product:, user:) && comparable?(real_result)
          # In-person proofing also checks a second address, which this does not support. Those
          # users are left out for both products, so that the two compare the same people.
          return if user.has_in_person_enrollment?

          SocureRiskosShadowJob.perform_later(
            product: product.to_s,
            step:,
            encrypted_arguments: Encryption::Encryptors::BackgroundProofingArgEncryptor.new.encrypt(
              { applicant_pii:, real_result:, passed: }.to_json,
            ),
            service_provider_issuer:,
            user_uuid: user.uuid,
          )
        rescue StandardError => err
          NewRelic::Agent.notice_error(err)
        end

        def self.in_percentage?(product:, user:)
          AbTests.all.fetch(AB_TESTS.fetch(product)).bucket(
            request: nil,
            service_provider: nil,
            session: nil,
            user:,
            user_session: nil,
          ) == :shadow
        end
        private_class_method :in_percentage?

        # Leaves out checks that already used RiskOS. By default it also leaves out people that
        # Socure did not check, since this could send Socure their details for the first time.
        def self.comparable?(real_result)
          attempts = [real_result, real_result[:alternate_result], *real_result[:attempts]&.values]
          apis = attempts.compact.pluck(:socure_api)
          return false if apis.include?(ApiSelector::RISKOS)

          apis.include?(ApiSelector::LEGACY) ||
            IdentityConfig.store.socure_riskos_shadow_other_vendors
        end
        private_class_method :comparable?
      end
    end
  end
end
