# frozen_string_literal: true

module DocAuth
  module Incode
    module Requests
      # Base class for Incode OMNI GET requests that retrieve onboarding results
      # for a completed WebSDK session. Follows the same Faraday/header conventions
      # as SessionStartRequest.
      class Request
        Result = Struct.new(:success, :body, :exception, keyword_init: true) do
          def success?
            success
          end
        end

        attr_reader :interview_id, :session_token

        def initialize(interview_id:, session_token:)
          @interview_id = interview_id
          @session_token = session_token
        end

        def fetch
          http_response = send_http_get_request
          if http_response&.success? && http_response.body.present?
            Result.new(
              success: true,
              body: JSON.parse(http_response.body, symbolize_names: true),
            )
          else
            handle_invalid_response(http_response)
          end
        rescue Faraday::ConnectionFailed, Faraday::TimeoutError, Faraday::SSLError,
               JSON::ParserError => e
          handle_connection_error(exception: e)
        end

        private

        # @return [String] OMNI path for this request, e.g. 'omni/get/ocr-data'
        def path
          raise NotImplementedError
        end

        def metric_name
          raise NotImplementedError
        end

        def handle_invalid_response(http_response)
          message = [
            self.class.name,
            'Unexpected HTTP response',
            http_response&.status,
          ].compact.join(' ')
          handle_connection_error(
            exception: DocAuth::RequestError.new(message, http_response&.status),
          )
        end

        def handle_connection_error(exception:)
          NewRelic::Agent.notice_error(exception)
          Result.new(success: false, exception: exception)
        end

        def send_http_get_request
          faraday_connection.get do |req|
            req.options.context = { service_name: metric_name }
            req.params[:id] = interview_id if interview_id.present?
          end
        end

        def faraday_connection
          Faraday.new(url: endpoint, headers: request_headers) do |conn|
            conn.request :instrumentation, name: 'request_metric.faraday'
            conn.adapter :net_http
            conn.options.timeout = timeout
          end
        end

        def endpoint
          "#{IdentityConfig.store.incode_api_url.to_s.chomp('/')}/#{path}"
        end

        def request_headers
          {
            'Accept' => 'application/json',
            'Content-Type' => 'application/json',
            'api-version' => '1.0',
            'x-api-key' => IdentityConfig.store.incode_api_key,
            'X-Incode-Hardware-Id' => session_token,
          }
        end

        def timeout
          IdentityConfig.store.incode_request_timeout_in_seconds
        end
      end
    end
  end
end
