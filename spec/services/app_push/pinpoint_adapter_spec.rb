require 'rails_helper'

RSpec.describe AppPush::PinpointAdapter, :freeze_time do
  let(:push_device) { create(:app_push_device) }
  let(:result) { { delivery_status: 'SUCCESSFUL', status_code: 200, message_id: 'message-1' } }
  let(:client) { Aws::Pinpoint::Client.new(region: 'us-west-2', stub_responses: true) }
  let(:message) do
    AppPush::Message.new(
      kind: 'sign_in',
      id: 'Zk3_abcdefgh',
      badge: 1,
      body: 'New sign-in to your account.',
      expires_at: 1.hour.from_now,
    )
  end

  subject(:response) { described_class.new.deliver(push_device:, message:) }

  before do
    allow(described_class).to receive(:client).and_return(client)
    allow(IdentityConfig.store).to receive(:native_app_push_pinpoint_config)
      .and_return({ 'region' => 'us-west-2', 'application_id' => 'app-1' })
    client.stub_responses(
      :send_messages,
      message_response: { application_id: 'app-1', result: { push_device.token => result } },
    )
  end

  def request
    client.api_requests.sole[:params]
  end

  # The client checks every request against AWS's own description of it, even when stubbed.
  it 'sends to an iPhone through Apple' do
    expect(response.status).to eq(:sent)
    expect(request[:application_id]).to eq('app-1')
    expect(request[:message_request][:addresses]).to eq(
      push_device.token => { channel_type: 'APNS' },
    )
    apns_message = request[:message_request][:message_configuration][:apns_message]
    expect(apns_message).to include(
      apns_push_type: 'alert', priority: '10', collapse_id: 'Zk3_abcdefgh', time_to_live: 3600,
    )
    expect(JSON.parse(apns_message[:raw_content])).to eq(
      JSON.parse(message.apns.to_json).deep_merge('aps' => { 'content-available' => 0 }),
    )
  end

  context 'with an iPhone running a development build' do
    let(:push_device) { create(:app_push_device, environment: 'development') }

    it 'sends through Apple’s sandbox' do
      response

      expect(request[:message_request][:addresses].values).to eq([{ channel_type: 'APNS_SANDBOX' }])
    end
  end

  context 'with an Android phone' do
    let(:push_device) { create(:app_push_device, :android) }

    it 'sends through Google' do
      expect(response.status).to eq(:sent)
      expect(request[:message_request][:addresses]).to eq(
        push_device.token => { channel_type: 'GCM' },
      )
      gcm_message = request[:message_request][:message_configuration][:gcm_message]
      expect(JSON.parse(gcm_message[:raw_content])).to eq(
        'fcmV1Message' => JSON.parse(message.fcm.to_json),
      )
    end
  end

  it 'reports what AWS said, and never the token' do
    expect(response.extra).to eq(
      delivery_status: 'SUCCESSFUL', status_code: 200, message_id: 'message-1', duration_ms: 0,
    )
  end

  [
    [:dead_token, 'PERMANENT_FAILURE', 410, 'Token is no longer valid'],
    [:dead_token, 'PERMANENT_FAILURE', 404, '{"pushProviderError":"UNREGISTERED"}'],
    [:permanent_failure, 'PERMANENT_FAILURE', 403, '{"pushProviderError":"InvalidProviderToken"}'],
    [:permanent_failure, 'PERMANENT_FAILURE', 400, '{"pushProviderError":"BadDeviceToken"}'],
    [:permanent_failure, 'PERMANENT_FAILURE', 400, nil],
    [:temporary_failure, 'TEMPORARY_FAILURE', 503, 'Service unavailable'],
    [:temporary_failure, 'THROTTLED', 429, 'Too many requests'],
    [:temporary_failure, 'UNKNOWN_FAILURE', 500, nil],
  ].each do |status, delivery_status, status_code, status_message|
    context "when the answer is #{delivery_status} #{status_code} #{status_message}" do
      let(:result) { { delivery_status:, status_code:, status_message: }.compact }

      it "is a #{status}" do
        expect(response.status).to eq(status)
      end
    end
  end

  [
    Aws::Pinpoint::Errors::TooManyRequestsException.new(nil, 'slow down'),
    Aws::STS::Errors::AccessDenied.new(nil, 'no role'),
    Aws::Errors::MissingCredentialsError.new,
    Seahorse::Client::NetworkingError.new(StandardError.new('timed out')),
  ].each do |error|
    it "can be tried again after #{error.class}" do
      allow(client).to receive(:send_messages).and_raise(error)

      expect(response.status).to eq(:temporary_failure)
      expect(response.extra).to eq(exception_class: error.class.name, duration_ms: 0)
    end
  end

  describe '.client' do
    before do
      allow(described_class).to receive(:client).and_call_original
      allow(IdentityConfig.store).to receive(:native_app_push_pinpoint_config).and_return(config)
      described_class.instance_variable_set(:@client, nil)
    end

    after { described_class.instance_variable_set(:@client, nil) }

    context 'with a role in another AWS account, as for text messages' do
      let(:config) do
        {
          'region' => 'us-east-1',
          'application_id' => 'app-1',
          'credential_role_arn' => 'arn:aws:iam::123456789012:role/push',
          'credential_role_session_name' => 'idp',
          'credential_external_id' => 'external-1',
        }
      end

      it 'takes on the role once' do
        credentials = Aws::Credentials.new('id', 'secret')
        sts_client = Aws::STS::Client.new(region: 'us-east-1', stub_responses: true)
        allow(Aws::STS::Client).to receive(:new).with(region: 'us-east-1').and_return(sts_client)
        expect(Aws::AssumeRoleCredentials).to receive(:new).once.with(
          role_arn: 'arn:aws:iam::123456789012:role/push',
          role_session_name: 'idp',
          external_id: 'external-1',
          client: sts_client,
        ).and_return(credentials)

        clients = Array.new(2) { described_class.client }

        expect(clients.uniq.sole.config).to have_attributes(region: 'us-east-1', credentials:)
      end
    end

    context 'with no role' do
      let(:config) { { 'region' => 'us-east-1', 'application_id' => 'app-1' } }

      it 'uses the server’s own AWS credentials' do
        expect(Aws::AssumeRoleCredentials).not_to receive(:new)
        expect(Aws::Pinpoint::Client).to receive(:new)
          .with({ region: 'us-east-1', retry_limit: 0 }).and_return(client)

        expect(described_class.client).to eq(client)
      end
    end
  end
end
