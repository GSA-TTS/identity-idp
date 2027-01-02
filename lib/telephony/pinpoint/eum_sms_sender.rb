# frozen_string_literal: true

module Telephony
  module Pinpoint
    # Sends one regional attempt. SmsSender owns routing; phone lookup stays on Pinpoint.
    class EumSmsSender
      OPT_OUT_REASON = 'DESTINATION_PHONE_NUMBER_OPTED_OUT'
      PROTECT_REASONS = %w[
        DESTINATION_COUNTRY_BLOCKED_BY_PROTECT_CONFIGURATION
        DESTINATION_PHONE_NUMBER_BLOCKED_BY_PROTECT_NUMBER_OVERRIDE
      ].freeze
      RECIPIENT_VALIDATION_REASONS = %w[
        CANNOT_PARSE FIELD_VALIDATION_FAILED INVALID_PARAMETER
      ].freeze
      LOGGABLE_REASONS = (PROTECT_REASONS + RECIPIENT_VALIDATION_REASONS + %w[
        DESTINATION_PHONE_NUMBER_OPTED_OUT DESTINATION_PHONE_NUMBER_NOT_VERIFIED
        NO_ORIGINATION_IDENTITIES_FOUND RESOURCE_NOT_ACTIVE MESSAGE_TYPE_MISMATCH
        SENDER_ID_NOT_REGISTERED SENDER_ID_REQUIRES_REGISTRATION SENDER_ID_NOT_SUPPORTED
        MISSING_PARAMETER INVALID_IDENTITY_FOR_DESTINATION_COUNTRY INVALID_ARN
        RESOURCE_NOT_ACCESSIBLE COUNTRY_CODE_MISMATCH DESTINATION_COUNTRY_BLOCKED
        INTERNATIONAL_SENDING_NOT_SUPPORTED MONTHLY_SPEND_LIMIT_REACHED_FOR_TEXT
        INSUFFICIENT_ACCOUNT_REPUTATION ACCOUNT_DISABLED OTHER
      ]).freeze

      # Do not log SDK exception messages: they can contain phone numbers or message content.
      LOG_FORMATTER = Aws::Log::Formatter.new(
        ':client_class :http_response_status_code :time :retries :operation [:error_class]',
      ).freeze

      # rubocop:disable Style/MutableConstant
      CLIENT_POOL = Hash.new do |pools, sms_config|
        pools[sms_config] = ConnectionPool.new(
          size: IdentityConfig.store.pinpoint_voice_pool_size,
        ) do
          build_client(sms_config)
        end
      end
      # rubocop:enable Style/MutableConstant

      def self.build_client(sms_config)
        Aws::PinpointSMSVoiceV2::Client.new(
          region: sms_config.region,
          credentials: AwsCredentialBuilder.new(sms_config).call,
          retry_limit: 0,
          max_attempts: 1,
          log_formatter: LOG_FORMATTER,
          instance_profile_credentials_timeout: 1,
          instance_profile_credentials_retries: 5,
        )
      end

      def deliver(message:, to:, sms_config:, origination_identity:)
        start = Time.zone.now
        if origination_identity.blank?
          return failure('UNKNOWN_FAILURE', 0, 'Missing origination identity', start: start)
        end

        # Check E.164 shape, not numbering-plan validity; metadata can lag new allocations.
        destination = Phonelib.parse(to).e164
        unless destination&.match?(/\A\+[1-9]\d{1,14}\z/)
          return failure(
            'PERMANENT_FAILURE',
            0,
            'Invalid destination phone number',
            start: start,
            error_class: PermanentFailureError,
          )
        end

        CLIENT_POOL[sms_config].with do |client|
          result = client.send_text_message(
            destination_phone_number: destination,
            origination_identity: origination_identity,
            message_body: message,
            message_type: 'TRANSACTIONAL',
            configuration_set_name: sms_config.configuration_set_name,
          )
          if result.message_id.blank?
            return failure('UNKNOWN_FAILURE', 200, 'Missing message ID', start: start)
          end

          accepted_response(result, start: start)
        end
      rescue Aws::PinpointSMSVoiceV2::Errors::ServiceError => error
        status, error_class = classify_error(error)
        failure(
          status,
          error.context.http_response.status_code,
          'EUM service error',
          start: start,
          request_id: request_id(error.context),
          error_class: error_class,
          reason: safe_reason(error),
        )
      rescue Seahorse::Client::NetworkingError => error
        # Only connection-establishment failures prove this single attempt was not sent.
        case error.original_error
        when Net::OpenTimeout, Errno::ECONNREFUSED, SocketError
          return failure(
            'TEMPORARY_FAILURE',
            0,
            'Connection failed before sending',
            start: start,
            error_class: TemporaryFailureError,
          )
        end

        # No idempotency token: other network failures may follow acceptance. Never fail over.
        failure(
          'UNKNOWN_FAILURE',
          0,
          'Network error; acceptance unknown',
          start: start,
          error_class: UnknownFailureError,
        )
      end

      private

      def accepted_response(result, start:)
        Response.new(
          success: true,
          extra: metadata(
            start: start, request_id: request_id(result.context), status_code: 200,
          ).merge(
            message_id: result.message_id,
            delivery_status: 'SUCCESSFUL',
            status_message: 'Accepted for sending; delivery not confirmed',
          ),
        )
      end

      def classify_error(error)
        case error
        when Aws::PinpointSMSVoiceV2::Errors::ThrottlingException,
             Aws::PinpointSMSVoiceV2::Errors::ServiceQuotaExceededException
          ['THROTTLED', RateLimitedError]
        when Aws::PinpointSMSVoiceV2::Errors::InternalServerException
          ['TEMPORARY_FAILURE', TemporaryFailureError]
        when Aws::PinpointSMSVoiceV2::Errors::ConflictException
          reason = error_data(error)[:reason]
          if reason == OPT_OUT_REASON
            ['PERMANENT_FAILURE', OptOutError]
          elsif PROTECT_REASONS.include?(reason)
            ['PERMANENT_FAILURE', PermanentFailureError]
          else
            ['UNKNOWN_FAILURE', UnknownFailureError]
          end
        when Aws::PinpointSMSVoiceV2::Errors::ValidationException
          if recipient_validation_error?(error)
            ['PERMANENT_FAILURE', PermanentFailureError]
          else
            ['UNKNOWN_FAILURE', UnknownFailureError]
          end
        else
          # Gateway errors, such as a bare 503, have no modeled error class.
          if error.context.http_response.status_code >= 500
            ['TEMPORARY_FAILURE', TemporaryFailureError]
          else
            ['UNKNOWN_FAILURE', UnknownFailureError]
          end
        end
      end

      def recipient_validation_error?(error)
        data = error_data(error)
        fields = Array(data[:fields])
        RECIPIENT_VALIDATION_REASONS.include?(data[:reason]) &&
          fields.present? &&
          # The service returns camelCase field names (destinationPhoneNumber).
          fields.all? do |field|
            field.respond_to?(:name) && field.name.to_s.casecmp?('DestinationPhoneNumber')
          end
      end

      def safe_reason(error)
        reason = error_data(error)[:reason]
        LOGGABLE_REASONS.include?(reason) ? reason : nil
      end

      # Generated reason/fields readers raise NameError when data is Aws::EmptyStructure.
      def error_data(error)
        data = error.data
        return {} unless data.is_a?(Struct)

        data.members.index_with { |member| data[member] }
      end

      def failure(status, code, message, start:, request_id: nil,
                  error_class: UnknownFailureError, reason: nil)
        Response.new(
          success: false,
          error: error_class.new("Pinpoint Error: #{status} - #{code}"),
          extra: metadata(start: start, request_id: request_id, status_code: code).merge(
            message_id: nil,
            delivery_status: status,
            status_message: message.gsub(/\d/, 'x'),
            api_error_reason: reason,
          ),
        )
      end

      def metadata(start:, request_id:, status_code:)
        {
          api: 'eum',
          request_id: request_id,
          status_code: status_code,
          duration_ms: Util.duration_ms(start: start, finish: Time.zone.now),
        }
      end

      def request_id(context)
        context.http_response.headers['x-amzn-requestid']
      end
    end
  end
end
