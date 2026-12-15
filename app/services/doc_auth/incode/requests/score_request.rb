# frozen_string_literal: true

module DocAuth
  module Incode
    module Requests
      # Fetches the ID validation scores for a completed Incode onboarding.
      # GET {incode_api_url}/omni/get/score?id={interview_id}
      class ScoreRequest < Request
        private

        def path
          'omni/get/score'
        end

        def metric_name
          'incode_doc_auth_score'
        end
      end
    end
  end
end
