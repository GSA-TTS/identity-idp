# frozen_string_literal: true

module DocAuth
  module Socure
    module Riskos
      # Gets the result of a document capture that started on RiskOS.
      class DocvResultRequest
        MODULE = 'documentverification'

        # @param [DocumentCaptureSession] document_capture_session
        # @param [String] eval_id
        def initialize(document_capture_session:, eval_id:)
          @document_capture_session = document_capture_session
          @eval_id = eval_id
        end

        # @return [DocAuth::Response]
        def fetch
          evaluation = client.fetch_evaluation(eval_id:)
          return incomplete_response(evaluation) unless evaluation.capture_completed?

          DocvResultResponse.new(
            evaluation:,
            check: evaluation.check!(MODULE),
            document_capture_session:,
          )
        rescue Proofing::TimeoutError, Proofing::Socure::Riskos::Error => err
          NewRelic::Agent.notice_error(err)
          failed_response(
            exception: err,
            vendor_status: err.try(:status),
            reference_id: err.try(:reference_id),
          )
        end

        private

        attr_reader :document_capture_session, :eval_id

        # The user has not finished, let the link expire or declined Socure's consent screen.
        def incomplete_response(evaluation)
          failed_response(
            vendor_status: evaluation.capture_status || 'CAPTURE_PENDING',
            socure_riskos: evaluation.analytics_attributes,
          )
        end

        def failed_response(exception: nil, **extra)
          DocAuth::Response.new(
            success: false,
            errors: { network: true },
            exception:,
            extra: { vendor: 'Socure', **extra }.compact,
          )
        end

        def client
          Proofing::Socure::Riskos::Client.new(service_name: 'socure_riskos_document_verification')
        end
      end
    end
  end
end
