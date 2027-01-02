# frozen_string_literal: true

module DocAuth
  module Socure
    module Riskos
      # Gets the result of a document capture that started on RiskOS.
      class DocvResultRequest
        MODULE = 'documentverification'

        # @param [DocumentCaptureSession] document_capture_session
        # @param [String] eval_id
        # @param [Proofing::Socure::Riskos::Evaluation, nil] evaluation that evaluation, if the
        #   caller already got it. A finished evaluation does not change, so it is not asked for
        #   again.
        # @param [Integer] max_retries 0 when a user is waiting for the page to load
        def initialize(
          document_capture_session:,
          eval_id:,
          evaluation: nil,
          max_retries: Proofing::Socure::Riskos::Client::MAX_RETRIES
        )
          @document_capture_session = document_capture_session
          @eval_id = eval_id
          @evaluation = evaluation
          @max_retries = max_retries
        end

        # @return [DocAuth::Response]
        def fetch
          evaluation = @evaluation || client.fetch_evaluation(eval_id:, max_retries:)
          return incomplete_response(evaluation) unless evaluation.capture_completed?

          DocvResultResponse.new(
            evaluation:,
            check: evaluation.check!(MODULE),
            document_capture_session:,
          )
        rescue Proofing::Socure::Riskos::CheckFailedError => err
          error_response(err, vendor_status: err.check_status, reference_id: err.reference_id)
        rescue Proofing::Socure::Riskos::RequestError => err
          error_response(err, vendor_status: err.status)
        rescue Proofing::TimeoutError => err
          error_response(err)
        end

        private

        attr_reader :document_capture_session, :eval_id, :max_retries

        # The user has not finished, let the link expire or declined Socure's consent screen.
        def incomplete_response(evaluation)
          failed_response(
            vendor_status: evaluation.capture_status || 'CAPTURE_PENDING',
            socure_riskos: evaluation.analytics_attributes,
          )
        end

        def error_response(err, **extra)
          NewRelic::Agent.notice_error(err)
          failed_response(exception: err, **extra)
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
