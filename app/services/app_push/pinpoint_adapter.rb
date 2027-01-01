# frozen_string_literal: true

module AppPush
  # AWS End User Messaging passes alerts to Apple and Google, in the same request that text messages
  # use. AWS holds the Apple and Google credentials, and this server calls no new hosts.
  class PinpointAdapter
    # One client for all alerts, because each new one has to ask AWS for credentials.
    def self.client
      @client ||= Aws::Pinpoint::Client.new(
        { region: config['region'], credentials:, retry_limit: 0 }.compact,
      )
    end

    def self.config
      IdentityConfig.store.native_app_push_pinpoint_config
    end

    private_class_method def self.credentials
      return if config['credential_role_arn'].blank?

      Aws::AssumeRoleCredentials.new(
        role_arn: config['credential_role_arn'],
        role_session_name: config['credential_role_session_name'],
        external_id: config['credential_external_id'],
        client: Aws::STS::Client.new(region: config['region']),
      )
    end

    # @return [Response]
    def deliver(push_device:, message:)
      started_at = Time.zone.now
      result = send_message(push_device:, message:)
      Response.new(
        status: status(result),
        extra: {
          delivery_status: result.delivery_status,
          status_code: result.status_code,
          message_id: result.message_id,
          duration_ms: duration_ms(started_at),
        },
      )
    rescue Aws::Errors::ServiceError,
           Aws::Errors::MissingCredentialsError,
           Seahorse::Client::NetworkingError => err
      Response.new(
        status: :temporary_failure,
        extra: { exception_class: err.class.name, duration_ms: duration_ms(started_at) },
      )
    end

    private

    def send_message(push_device:, message:)
      channel_type, message_configuration =
        push_device.platform == 'ios' ? apns(push_device, message) : fcm(message)

      self.class.client.send_messages(
        application_id: self.class.config['application_id'],
        message_request: {
          addresses: { push_device.token => { channel_type: } },
          message_configuration:,
        },
      ).message_response.result.values.first
    end

    def apns(push_device, message)
      # AWS refuses a payload of our own without content-available. 0 means an alert people see.
      raw_content = message.apns.deep_merge(aps: { 'content-available': 0 }).to_json

      [
        push_device.environment == 'development' ? 'APNS_SANDBOX' : 'APNS',
        {
          apns_message: {
            raw_content:,
            apns_push_type: 'alert',
            priority: '10',
            collapse_id: message.id,
            time_to_live: message.seconds_left,
          },
        },
      ]
    end

    def fcm(message)
      ['GCM', { gcm_message: { raw_content: { fcmV1Message: message.fcm }.to_json } }]
    end

    def status(result)
      return :dead_token if dead_token?(result)

      case result.delivery_status
      when 'SUCCESSFUL' then :sent
      when 'PERMANENT_FAILURE', 'OPT_OUT', 'DUPLICATE' then :permanent_failure
      else :temporary_failure
      end
    end

    # Apple says 410 and Google says UNREGISTERED once the app is gone from a phone. Any other
    # failure could be our own, such as an expired key, and must not cost people their alerts.
    def dead_token?(result)
      result.status_code == 410 || result.status_message.to_s.match?(/\bunregistered\b/i)
    end

    def duration_ms(started_at)
      ((Time.zone.now - started_at) * 1000).round
    end
  end
end
