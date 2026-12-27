# frozen_string_literal: true

module DocAuth
  module Socure
    module Riskos
      # Gets the images from a document capture that started on RiskOS. The files are the same as on
      # the legacy API, but inside a folder. The ZIP can also have files that a reviewer attached.
      class ImagesRequest < DocAuth::Socure::Requests::ImagesRequest
        IMAGE_FOLDER = 'user_uploaded/document_verification/'

        FailedRequest = Data.define(:status) do
          def success? = false

          def body = ''
        end

        # @param [String] eval_id
        def initialize(eval_id:, **)
          super(**)
          @eval_id = eval_id
        end

        private

        attr_reader :eval_id

        def socure_api
          Proofing::Socure::ApiSelector::RISKOS
        end

        def send_http_request
          @http_response = client.fetch_documents(eval_id:)
        rescue Proofing::TimeoutError, Proofing::Socure::Riskos::Error => err
          @http_response = FailedRequest.new(status: err.try(:status))
        end

        def zip_entries(body)
          super.select { |entry| entry.name.start_with?(IMAGE_FOLDER) }
        end

        def entry_name_to_type
          super.transform_keys { |name| "#{IMAGE_FOLDER}#{name}" }
        end

        def client
          Proofing::Socure::Riskos::Client.new(service_name: 'socure_riskos_images')
        end
      end
    end
  end
end
