# frozen_string_literal: true

module Proofing
  module Socure
    module Riskos
      module Requests
        class PhoneRiskRequest < Riskos::Request
          MODULE = 'phonerisk'

          def individual
            super.merge({ email: input.email }.compact_blank)
          end

          private

          def workflow
            IdentityConfig.store.socure_riskos_workflow_phone_risk
          end

          def service_name
            'socure_riskos_phone_risk'
          end

          def build_response(evaluation)
            Responses::PhoneRiskResponse.new(
              evaluation:,
              check: evaluation.check!(MODULE),
              bypasses_enabled: !!config.bypasses_enabled,
            )
          end
        end
      end
    end
  end
end
