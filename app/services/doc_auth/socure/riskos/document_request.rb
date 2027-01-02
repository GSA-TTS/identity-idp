# frozen_string_literal: true

module DocAuth
  module Socure
    module Riskos
      # Starts a document capture by creating a RiskOS evaluation, which then waits for the user.
      # Returns the same hash as the legacy request, plus the eval_id.
      class DocumentRequest < DocAuth::Socure::Requests::DocumentRequest
        # A user is waiting for the page to load. This has to be shorter than our own limit for a
        # page (rack_timeout_service_timeout_seconds), or they would not get the error page.
        TIMEOUT_IN_SECONDS = 10

        # RiskOS has no capture flows for mobile driver's licenses or image sharing yet, so those
        # stay on the legacy API. So does a capture whose flow is not configured: RiskOS would use
        # its default flow, which can ask for a selfie that is not needed. The legacy local mock
        # only answers for the legacy API, so it keeps captures there unless the RiskOS mock is on.
        #
        # @param [DocumentCaptureSession] document_capture_session
        # @param [Boolean] liveness_checking_required
        # @return [Boolean]
        def self.available_for?(document_capture_session:, liveness_checking_required:)
          flow_name(liveness_checking_required:).present? &&
            !document_capture_session.mdl_requested? &&
            !document_capture_session.document_images_sharing_allowed? &&
            (!DocAuth::Mock::Socure.instance.enabled? ||
              Proofing::Mock::SocureRiskos.instance.enabled?)
        end

        # @param [Boolean] liveness_checking_required
        # @return [String] name of a capture flow in the RiskOS dashboard
        def self.flow_name(liveness_checking_required:)
          liveness_checking_required ?
            IdentityConfig.store.socure_riskos_docv_use_case_key_id_w_selfie :
            IdentityConfig.store.socure_riskos_docv_use_case_key_id_only
        end

        def socure_api
          Proofing::Socure::ApiSelector::RISKOS
        end

        def fetch
          evaluation = client.create_evaluation(
            workflow: IdentityConfig.store.socure_riskos_workflow_docv,
            individual:,
            user_uuid: customer_user_id,
            timeout: TIMEOUT_IN_SECONDS,
          )
          capture_request = evaluation.capture_request!

          {
            referenceId: capture_request.reference_id,
            data: capture_request.body['data'].slice('docvTransactionToken', 'url').symbolize_keys,
            eval_id: evaluation.eval_id,
          }
        rescue Proofing::Socure::Riskos::CheckFailedError => err
          handle_connection_error(exception: err, reference_id: err.reference_id)
        rescue Proofing::TimeoutError, Proofing::Socure::Riskos::RequestError => err
          handle_connection_error(exception: err)
        end

        private

        # The legacy API gets the email address when it is asked for the result.
        def individual
          {
            email: document_capture_session.user&.last_sign_in_email_address&.email,
            docv: { config: config.compact.transform_keys { |key| key.to_s.underscore } },
          }.compact
        end

        def use_case_key
          self.class.flow_name(liveness_checking_required:)
        end

        def client
          Proofing::Socure::Riskos::Client.new(service_name: 'socure_riskos_document_request')
        end
      end
    end
  end
end
