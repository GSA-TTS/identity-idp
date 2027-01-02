require 'rails_helper'

RSpec.describe Telephony::Pinpoint::EumSmsSender do
  include_context 'telephony'

  let(:sms_config) { Telephony.config.pinpoint.sms_configs.first }
  let(:client) { Aws::PinpointSMSVoiceV2::Client.new(stub_responses: true, region: 'us-west-2') }
  let(:request_context) { Seahorse::Client::RequestContext.new }
  let(:recipient) { '+12025550100' }
  subject(:response) do
    described_class.new.deliver(
      message: 'Test message', to: recipient, sms_config: sms_config,
      origination_identity: '+12025550101'
    )
  end

  before do
    sms_config.api = 'eum'
    sms_config.configuration_set_name = 'identitysandbox-gov'
    stub_const(
      "#{described_class}::CLIENT_POOL",
      { sms_config => FakeConnectionPool.new { client } },
    )
    client.stub_responses(:send_text_message, message_id: 'test-message-id')
    request_context.http_response.status_code = 400
    request_context.http_response.headers['x-amzn-requestid'] = 'test-request-id'
  end

  it 'sends transactional SMS with the configuration set and origination identity' do
    expect(response.success?).to eq(true)
    expect(client.api_requests.last[:params]).to eq(
      destination_phone_number: recipient,
      origination_identity: '+12025550101',
      message_body: 'Test message',
      message_type: 'TRANSACTIONAL',
      configuration_set_name: 'identitysandbox-gov',
    )
  end

  it 'sends display-formatted app phone numbers in E.164 format' do
    described_class.new.deliver(
      message: 'Test message', to: '+1 202-555-0100', sms_config: sms_config,
      origination_identity: '+12025550101'
    )
    expect(client.api_requests.last[:params][:destination_phone_number]).to eq('+12025550100')
  end

  it 'constructs a regional client with the existing credentials, no retries, and safe logging' do
    credentials = Aws::Credentials.new('test-access-key', 'test-secret-key')
    builder = instance_double(Telephony::Pinpoint::AwsCredentialBuilder, call: credentials)
    allow(Telephony::Pinpoint::AwsCredentialBuilder).to receive(:new)
      .with(sms_config).and_return(builder)
    expect(Aws::PinpointSMSVoiceV2::Client).to receive(:new).with(
      region: sms_config.region,
      credentials: credentials,
      retry_limit: 0,
      max_attempts: 1,
      log_formatter: described_class::LOG_FORMATTER,
      instance_profile_credentials_timeout: 1,
      instance_profile_credentials_retries: 5,
    )
    described_class.build_client(sms_config)
  end

  %w[legacy standard adaptive].each do |mode|
    context "with #{mode} SDK retries configured" do
      let(:request) { stub_request(:post, 'https://sms-voice.us-west-2.amazonaws.com/') }

      before do
        sms_config.region = 'us-west-2'
        allow(ENV).to receive(:[]).and_call_original
        allow(ENV).to receive(:[]).with('AWS_RETRY_MODE').and_return(mode)
        allow(ENV).to receive(:[]).with('AWS_MAX_ATTEMPTS').and_return('3')
        builder = instance_double(
          Telephony::Pinpoint::AwsCredentialBuilder,
          call: Aws::Credentials.new('test-access-key', 'test-secret-key'),
        )
        allow(Telephony::Pinpoint::AwsCredentialBuilder).to receive(:new).and_return(builder)
        actual_client = described_class.build_client(sms_config)
        stub_const(
          "#{described_class}::CLIENT_POOL",
          { sms_config => FakeConnectionPool.new { actual_client } },
        )
      end

      it 'makes only one HTTP attempt on a retryable service failure' do
        request.to_return(
          status: 500,
          headers: { 'x-amzn-errortype' => 'InternalServerException' },
          body: '{"Message":"Internal error"}',
        )

        expect(response.error).to be_a(Telephony::TemporaryFailureError)
        expect(request).to have_been_requested.once
      end

      [500, 502, 503].each do |status|
        it "allows failover for a #{status} without an error type" do
          request.to_return(status: status)

          expect(response.error).to be_a(Telephony::TemporaryFailureError)
          expect(response.extra).to include(delivery_status: 'TEMPORARY_FAILURE')
          expect(request).to have_been_requested.once
        end
      end

      it 'does not retry an ambiguous network failure' do
        request.to_raise(Net::ReadTimeout)

        expect(response.error).to be_a(Telephony::UnknownFailureError)
        expect(request).to have_been_requested.once
      end
    end
  end

  context 'with an E.164-shaped destination unknown to local numbering metadata' do
    let(:recipient) { '+999' }

    it 'leaves numbering-plan validation to the service' do
      client.stub_responses(:send_text_message, 'ValidationException')
      expect(response.success?).to eq(false)
      expect(client.api_requests.last[:params][:destination_phone_number]).to eq(recipient)
    end
  end

  [nil, '', 'not-a-number', '+1234567890123456'].each do |invalid_number|
    context "with destination #{invalid_number.inspect}" do
      let(:recipient) { invalid_number }

      it 'returns a recipient failure without calling AWS or logging the input' do
        expect(client).not_to receive(:send_text_message)
        expect(response.error).to be_a(Telephony::PermanentFailureError)
        expect(response.extra).to include(
          delivery_status: 'PERMANENT_FAILURE',
          status_message: 'Invalid destination phone number',
        )
        expect(response.to_h.to_json).not_to include(invalid_number) if invalid_number.present?
      end
    end
  end

  it 'reports API acceptance rather than handset delivery' do
    expect(response.extra).to include(
      api: 'eum', message_id: 'test-message-id', delivery_status: 'SUCCESSFUL',
      status_code: 200, status_message: 'Accepted for sending; delivery not confirmed'
    )
    expect(response.extra[:duration_ms]).to be >= 0
  end

  it 'extracts the AWS request ID' do
    client.stub_responses(
      :send_text_message, {
        status_code: 200,
        headers: { 'x-amzn-requestid' => 'test-request-id' },
        body: '{"MessageId":"test-message-id"}',
      }
    )
    expect(response.extra[:request_id]).to eq('test-request-id')
  end

  it 'fails closed if acceptance has no message ID' do
    client.stub_responses(:send_text_message, {})
    expect(response.success?).to eq(false)
    expect(response.error).to be_a(Telephony::UnknownFailureError)
  end

  it 'does not send without an explicit origination identity' do
    expect(client).not_to receive(:send_text_message)
    result = described_class.new.deliver(
      message: 'Test', to: recipient, sms_config: sms_config, origination_identity: nil,
    )
    expect(result.extra[:delivery_status]).to eq('UNKNOWN_FAILURE')
  end

  {
    'ThrottlingException' => ['THROTTLED', Telephony::RateLimitedError],
    'ServiceQuotaExceededException' => ['THROTTLED', Telephony::RateLimitedError],
    'InternalServerException' => ['TEMPORARY_FAILURE', Telephony::TemporaryFailureError],
    'AccessDeniedException' => ['UNKNOWN_FAILURE', Telephony::UnknownFailureError],
    'ResourceNotFoundException' => ['UNKNOWN_FAILURE', Telephony::UnknownFailureError],
  }.each do |exception, (status, error_class)|
    it "maps #{exception} without logging raw exception text" do
      error = Aws::PinpointSMSVoiceV2::Errors.const_get(exception).new(
        request_context, "Rejected #{recipient} code 123456"
      )
      allow(client).to receive(:send_text_message).and_raise(error)
      expect(response.error).to be_a(error_class)
      expect(response.extra).to include(delivery_status: status, request_id: 'test-request-id')
      expect(response.to_h.to_json).not_to include(recipient, '123456')
      expect(response.extra[:status_message]).not_to match(/\d/)
      if status == 'UNKNOWN_FAILURE'
        # All clauses of pinpoint_telephony_sms_failed_other, including non-null status.
        event = response.to_h.merge(adapter: 'pinpoint', channel: 'sms')
        expect(event).to include(adapter: 'pinpoint', channel: 'sms', success: false)
        expect(event[:delivery_status]).to be_present
        expect(event[:delivery_status]).not_to eq('THROTTLED')
        expect(event[:delivery_status]).not_to eq('PERMANENT_FAILURE')
      end
    end
  end

  {
    'DESTINATION_PHONE_NUMBER_OPTED_OUT' => Telephony::OptOutError,
    'DESTINATION_COUNTRY_BLOCKED_BY_PROTECT_CONFIGURATION' => Telephony::PermanentFailureError,
    'DESTINATION_PHONE_NUMBER_BLOCKED_BY_PROTECT_NUMBER_OVERRIDE' => Telephony::PermanentFailureError,
  }.each do |reason, error_class|
    it "maps recipient conflict #{reason}" do
      error = Aws::PinpointSMSVoiceV2::Errors::ConflictException.new(
        request_context, 'Rejected', Aws::PinpointSMSVoiceV2::Types::ConflictException.new(
          reason: reason,
        )
      )
      allow(client).to receive(:send_text_message).and_raise(error)
      expect(response.error).to be_a(error_class)
      expect(response.extra[:delivery_status]).to eq('PERMANENT_FAILURE')
      expect(response.extra[:api_error_reason]).to eq(reason)
      expect(response.error.message).to eq('Pinpoint Error: PERMANENT_FAILURE - 400')
    end
  end

  [
    ['SENDER_ID_NOT_REGISTERED', ['OriginationIdentity']],
    ['MISSING_PARAMETER', ['OriginationIdentity']],
    ['INVALID_PARAMETER', ['ConfigurationSetName']],
    ['FIELD_VALIDATION_FAILED', ['OriginationIdentity']],
    # No origination identity for the destination country is a configuration gap.
    ['INVALID_IDENTITY_FOR_DESTINATION_COUNTRY', ['destinationPhoneNumber']],
    ['OTHER', []],
  ].each do |reason, fields|
    it "keeps configuration validation #{reason} visible to the failed_other filter" do
      error = Aws::PinpointSMSVoiceV2::Errors::ValidationException.new(
        request_context, 'Rejected', Aws::PinpointSMSVoiceV2::Types::ValidationException.new(
          reason: reason,
          fields: fields.map do |name|
            Aws::PinpointSMSVoiceV2::Types::ValidationExceptionField.new(name: name, message: 'bad')
          end,
        )
      )
      allow(client).to receive(:send_text_message).and_raise(error)
      event = response.to_h.merge(adapter: 'pinpoint', channel: 'sms')
      # terraform/app/cloudwatch-filters-idp.tf: pinpoint_telephony_sms_failed_other.
      expect(event).to include(adapter: 'pinpoint', success: false, channel: 'sms')
      expect(event[:delivery_status]).to be_present
      expect(event[:delivery_status]).not_to eq('THROTTLED')
      expect(event[:delivery_status]).not_to eq('PERMANENT_FAILURE')
      expect(response.error).to be_a(Telephony::UnknownFailureError)
    end
  end

  it 'maps validation scoped only to the destination as a recipient failure' do
    error = Aws::PinpointSMSVoiceV2::Errors::ValidationException.new(
      request_context, 'Invalid destination', Aws::PinpointSMSVoiceV2::Types::ValidationException.new(
        reason: 'INVALID_PARAMETER',
        fields: [
          # Field name casing as returned by the live service.
          Aws::PinpointSMSVoiceV2::Types::ValidationExceptionField.new(
            name: 'destinationPhoneNumber', message: "Invalid #{recipient}",
          ),
        ],
      )
    )
    allow(client).to receive(:send_text_message).and_raise(error)
    expect(response.error).to be_a(Telephony::PermanentFailureError)
    expect(response.to_h.to_json).not_to include(recipient)
  end

  it 'does not log unrecognized reason strings' do
    error = Aws::PinpointSMSVoiceV2::Errors::ConflictException.new(
      request_context, 'Rejected', Aws::PinpointSMSVoiceV2::Types::ConflictException.new(
        reason: "Unknown reason #{recipient}",
      )
    )
    allow(client).to receive(:send_text_message).and_raise(error)
    expect(response.extra[:api_error_reason]).to be_nil
    expect(response.to_h.to_json).not_to include(recipient)
  end

  [Net::OpenTimeout, Errno::ECONNREFUSED, SocketError].each do |error_class|
    it "allows failover for #{error_class} without exposing exception text" do
      allow(client).to receive(:send_text_message).and_raise(
        Seahorse::Client::NetworkingError.new(error_class.new("Network failure #{recipient}")),
      )
      expect(response.error).to be_a(Telephony::TemporaryFailureError)
      expect(response.extra[:delivery_status]).to eq('TEMPORARY_FAILURE')
      expect(response.to_h.to_json).not_to include(recipient)
    end
  end

  [Net::ReadTimeout, Net::WriteTimeout, Errno::ECONNRESET, Errno::ETIMEDOUT,
   OpenSSL::SSL::SSLError, IOError].each do |error_class|
    it "treats #{error_class} as unknown acceptance without exposing exception text" do
      allow(client).to receive(:send_text_message).and_raise(
        Seahorse::Client::NetworkingError.new(error_class.new("Network failure #{recipient}")),
      )
      expect(response.error).to be_a(Telephony::UnknownFailureError)
      expect(response.extra[:delivery_status]).to eq('UNKNOWN_FAILURE')
      expect(response.to_h.to_json).not_to include(recipient)
    end
  end

  it 'omits raw error text from the SDK formatter' do
    context = request_context
    context.client = client
    context.operation_name = :send_text_message
    context[:logging_started_at] = Time.zone.now
    context[:logging_completed_at] = Time.zone.now
    error = Aws::PinpointSMSVoiceV2::Errors::ValidationException.new(
      context, "Invalid #{recipient}"
    )
    sdk_response = Seahorse::Client::Response.new(context: context, error: error)
    expect(described_class::LOG_FORMATTER.format(sdk_response)).not_to include(recipient)
  end
end
