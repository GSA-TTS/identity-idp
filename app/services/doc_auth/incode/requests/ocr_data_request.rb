# frozen_string_literal: true

module DocAuth
  module Incode
    module Requests
      # Fetches the OCR data (parsed document PII) for a completed Incode onboarding.
      # GET {incode_api_url}/omni/get/ocr-data?id={interview_id}
      class OcrDataRequest < Request
        private

        def path
          'omni/get/ocr-data'
        end

        def metric_name
          'incode_doc_auth_ocr_data'
        end
      end
    end
  end
end
