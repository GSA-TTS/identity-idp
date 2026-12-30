# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      module Requests
        class KycRequest < Riskos::Request
          # The workflow decides which of Socure's two identity checks runs: Verify or Verify Plus.
          MODULES = %w[kyc kycplus].freeze

          def individual
            super.merge(
              {
                national_id: input.ssn,
                date_of_birth: input.dob&.to_date&.to_s,
                email: config.user_email,
                additional_context: {
                  user_consent: true,
                  consent_timestamp: input.consent_given_at&.to_time&.iso8601,
                }.compact,
              }.compact_blank,
            )
          end

          # RiskOS only passes this on from data.custom. It ignores it in data.individual.
          def custom
            { country_of_origin: 'US' }
          end

          private

          def workflow
            IdentityConfig.store.socure_riskos_workflow_kyc
          end

          def service_name
            'socure_riskos_kyc'
          end

          def build_response(evaluation)
            Responses::KycResponse.new(evaluation:, check: evaluation.check!(*MODULES))
          end
        end
      end
    end
  end
end
