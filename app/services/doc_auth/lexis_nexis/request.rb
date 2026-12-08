# frozen_string_literal: true

module DocAuth
  module LexisNexis
    class Request < DocAuth::BaseRequest
      attr_reader :config, :user_uuid, :uuid_prefix

      def initialize(config:, user_uuid: nil, uuid_prefix: nil)
        @config = config
        @user_uuid = user_uuid
        @uuid_prefix = uuid_prefix
      end

      private

      def handle_invalid_response_hook(exception:, response_body:, **_args)
        handle_connection_error(
          exception: exception,
          status_code: response_body.dig('status', 'code'),
          status_message: response_body.dig('status', 'message'),
        )
      end

      def handle_connection_error(exception:, status_code: nil, status_message: nil)
        DocAuth::Response.new(
          success: false,
          errors: { network: true },
          exception: exception,
          extra: {
            vendor: 'TrueID',
            selfie_live: false,
            selfie_quality_good: false,
            vendor_status_code: status_code,
            vendor_status_message: status_message,
            reference: @reference,
          }.compact,
        )
      end

      def connection(retry_options:)
        Faraday.new(url: endpoint, headers: request_headers) do |conn|
          conn.request :retry, retry_options
          conn.request :instrumentation, name: 'request_metric.faraday'
          conn.request :authorization, :basic, username, password unless hmac_auth_enabled?
          conn.adapter :net_http
          conn.options.timeout = timeout
        end
      end

      def endpoint
        URI.join(config.base_url, path).to_s
      end

      def path
        "/restws/identity/v3/accounts/#{account_id}/workflows/#{workflow}/conversations"
      end

      def workflow
        raise NotImplementedError
      end

      def request_headers
        headers = {
          Accept: 'application/json',
          'Content-Type': 'application/json',
        }
        headers['Authorization'] = hmac_authorization if hmac_auth_enabled?
        headers
      end

      def hmac_auth_enabled?
        IdentityConfig.store.lexisnexis_hmac_auth_enabled
      end

      # Example HMAC auth header from RDP_REST_V3_DecisioningGuide_March22.pdf, page 21
      def hmac_authorization
        Proofing::LexisNexis::RequestSigner.new(
          config: config,
          message_body: body,
          path: path,
        ).hmac_authorization
      end

      def settings
        @reference = uuid
        {
          Type: 'Initiate',
          Settings: {
            Mode: request_mode,
            Locale: config.locale,
            Venue: 'online',
            Reference: @reference,
          },
        }
      end

      def uuid
        return SecureRandom.uuid unless user_uuid

        uuid = user_uuid

        if uuid_prefix.present?
          "#{uuid_prefix}:#{uuid}"
        else
          uuid
        end
      end

      def username
        raise NotImplementedError
      end

      def password
        raise NotImplementedError
      end

      def account_id
        config.account_id
      end

      def request_mode
        config.request_mode
      end

      def timeout
        IdentityConfig.store.lexisnexis_trueid_timeout
      end
    end
  end
end
