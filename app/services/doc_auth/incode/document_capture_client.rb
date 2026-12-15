# frozen_string_literal: true

module DocAuth
  module Incode
    # Fetches the OCR data and ID validation scores for a completed Incode
    # onboarding and returns a DocAuth::Response carrying the document PII.
    class DocumentCaptureClient
      attr_reader :interview_id, :session_token

      def initialize(interview_id:, session_token:)
        @interview_id = interview_id
        @session_token = session_token
      end

      def fetch
        ocr_result = Requests::OcrDataRequest.new(interview_id:, session_token:).fetch
        score_result = Requests::ScoreRequest.new(interview_id:, session_token:).fetch

        unless ocr_result.success? && score_result.success?
          return connection_error_response(ocr_result, score_result)
        end

        Responses::DocumentCaptureResponse.new(
          ocr_data: ocr_result.body,
          score: score_result.body,
        )
      end

      private

      def connection_error_response(ocr_result, score_result)
        DocAuth::Response.new(
          success: false,
          errors: { network: true },
          exception: ocr_result.exception || score_result.exception,
        )
      end
    end
  end
end
