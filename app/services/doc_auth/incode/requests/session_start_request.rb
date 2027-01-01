# frozen_string_literal: true

module DocAuth
  module Incode
    module Requests
      class SessionStartRequest < DocAuth::BaseRequest
        attr_reader :document_capture_session_uuid, :user_uuid

        def initialize(document_capture_session_uuid:, user_uuid:)
          @document_capture_session_uuid = document_capture_session_uuid
          @user_uuid = user_uuid
        end

        private

        def successful_response?(response)
          response&.success? && response.body.present?
        end

        def http_method
          :post
        end

        def body
          {
            countryCode: 'ALL',
            configurationId: IdentityConfig.store.incode_flow_id,
            externalCustomerId: user_uuid,
            customFields: {
              externalId: document_capture_session_uuid,
              externalCustomerId: user_uuid,
            },
          }.to_json
        end

        def handle_http_response(http_response)
          parsed = JSON.parse(http_response.body, symbolize_names: true)
          return handle_invalid_response(http_response) if parsed[:token].blank?

          {
            success: true,
            token: parsed[:token],
            interview_id: parsed[:interviewId],
          }
        rescue JSON::ParserError => e
          handle_connection_error(exception: e)
        end

        def handle_invalid_response_hook(exception:, **_args)
          handle_connection_error(exception:)
        end

        def handle_connection_error(exception:)
          NewRelic::Agent.notice_error(exception)
          {
            success: false,
            errors: { network: true },
            exception: exception,
          }
        end

        def endpoint
          "#{IdentityConfig.store.incode_api_url.to_s.chomp('/')}/omni/start"
        end

        def request_headers
          {
            'Accept' => 'application/json',
            'Content-Type' => 'application/json',
            'api-version' => '1.0',
            'x-api-key' => IdentityConfig.store.incode_api_key,
          }
        end

        def metric_name
          'incode_doc_auth_session_start'
        end

        def timeout
          IdentityConfig.store.incode_request_timeout_in_seconds
        end
      end
    end
  end
end
