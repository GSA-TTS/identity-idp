# frozen_string_literal: true

module Proofing
  module Clear1
    class Request < DocAuth::BaseRequest
      class RequestError < StandardError
        def initialize(message, error_code)
          @error_code = error_code
          super(message)
        end
      end

      attr_accessor :state_uuid

      VENDOR_NAME = Idp::Constants::Vendors::CLEAR1

      private

      def retry_options
        {
          max: 2,
          interval: 0.05,
          interval_randomness: 0.5,
          backoff_factor: 2,
          retry_statuses: [404, 500],
          retry_block: lambda do |env:, options:, retry_count:, exception:, will_retry_in:|
            NewRelic::Agent.notice_error(exception, custom_params: { retry: retry_count })
          end,
        }
      end

      def request_headers
        {
          'Content-Type': 'application/json',
          Authorization: "Bearer #{IdentityConfig.store.idv_clear1_api_key}",
        }
      end

      def request_error(message, error_code)
        RequestError.new(message, error_code)
      end

      def handle_invalid_response_hook(exception:, **_args)
        handle_connection_error(exception:)
      end

      def handle_connection_error(exception:)
        FormResponse.new(
          success: false,
          errors: { network: true, clear1: true },
          extra: {
            vendor_name: VENDOR_NAME,
            exception:,
          },
        )
      end

      def timeout
        15
      end
    end
  end
end
