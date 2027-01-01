# frozen_string_literal: true

module DocAuth
  module Dos
    class Request < DocAuth::BaseRequest
      attr_accessor :correlation_id

      private

      def handle_invalid_response_hook(exception:, response_body:, http_response:)
        # Handle both nested error format and simple string error format
        error_value = response_body['error']
        error_code, error_message, error_reason = case error_value
        when Hash
          # Nested format: {"error": {"code": "...", "message": "...", "reason": "..."}}
          [error_value['code'], error_value['message'], error_value['reason']]
        when String
          # Simple format: {"error": "Invalid Client"} or {"error": "Authentication denied."}
          [nil, error_value, nil]
        else
          [nil, nil, nil]
        end

        handle_connection_error(
          exception: exception,
          error_code: error_code,
          error_message: error_message,
          error_reason: error_reason,
          correlation_id_received: http_response.headers['X-Correlation-ID'],
        )
      end

      def handle_connection_error(
        exception:,
        error_code: nil,
        error_message: nil,
        error_reason: nil,
        correlation_id_received: nil
      )
        NewRelic::Agent.notice_error(exception)
        DocAuth::Response.new(
          success: false,
          errors: { network: true, passport: true },
          exception: exception,
          extra: {
            vendor_name: 'dos:passport',
            error_code: error_code,
            error_message: error_message,
            error_reason: error_reason,
            correlation_id_sent: correlation_id,
            correlation_id_received:,
          },
        )
      end

      def http_method
        :get
      end

      def max_retries
        IdentityConfig.store.dos_passport_mrz_maxretry
      end

      def timeout
        IdentityConfig.store.dos_passport_mrz_timeout_seconds
      end
    end
  end
end
