# frozen_string_literal: true

module DocAuth
  module Socure
    class Request < DocAuth::BaseRequest
      private

      def successful_response?(http_response)
        http_response&.success? && http_response.body.length > 0
      end

      def handle_invalid_response_hook(exception:, response_body:, **_args)
        handle_connection_error(
          exception: exception,
          status: response_body.dig('status'),
          status_message: response_body.dig('msg'),
          reference_id: response_body.dig('referenceId'),
        )
      end

      def handle_connection_error(exception:, status: nil, status_message: nil,
                                  reference_id: nil)
        NewRelic::Agent.notice_error(exception)
        {
          success: false,
          errors: { network: true },
          exception: exception,
          extra: {
            vendor: 'Socure',
            vendor_status: status,
            vendor_status_message: status_message,
            reference_id:,
          }.compact,
        }
      end

      def content_type
        'application/json'
      end

      def request_headers(extras = {})
        {
          'Content-Type': content_type,
          Authorization: "SocureApiKey #{IdentityConfig.store.socure_idplus_api_key}",
        }.merge(extras)
      end

      def timeout
        60
      end
    end
  end
end
