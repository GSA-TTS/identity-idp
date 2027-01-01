require 'rails_helper'

# The agency's side of sealed messages, with a real machine token and a phone's real key.
RSpec.describe 'messages from agencies' do
  let(:user) { create(:user, :fully_registered) }
  let(:signing_key) { new_sealing_key }
  let(:sender) { register_message_sender(user:, signing_key:) }
  let(:audience) { 'http://www.example.com/api/agency' }
  let(:scope) { 'messages' }
  let(:token) do
    ClientCredentials::AccessTokenIssuer.issue(
      client_id: sender.issuer, audience:, scopes: [scope],
    ).token
  end
  let(:recipient) do
    AgencyIdentity.create!(user:, agency: sender.agency, uuid: SecureRandom.uuid).uuid
  end
  let(:phone_key) { new_sealing_key }
  let!(:phone) do
    create(:agency_message_device, user:, issuer: sender.issuer, private_key: phone_key)
  end
  let(:idempotency_key) { SecureRandom.uuid }
  let(:words) { { 'title' => 'Your letter', 'text' => 'It is ready.' } }
  let(:analytics) { FakeAnalytics.new }

  before do
    allow(IdentityConfig.store).to receive_messages(
      agency_messages_enabled: true,
      feature_client_credentials_enabled: true,
      client_credentials_clients: [
        { 'issuer' => sender.issuer, 'scopes' => [scope], 'audiences' => [audience] },
      ],
    )
    allow_any_instance_of(Api::AgencyMessagesController)
      .to receive(:analytics).and_return(analytics)
  end

  def context_for(device_id, template: 'letter-ready')
    SealedEnvelope.notice_context(
      agency: sender.issuer, recipient:, category: 'status', template:, device: device_id,
    )
  end

  def seal(device_id: phone.uuid, key: phone.public_key, signing_key: self.signing_key)
    SealedEnvelope.seal(words, recipient: key, signing_key:, context: context_for(device_id))
  end

  def headers(**more)
    { 'Authorization' => "Bearer #{token}", 'Idempotency-Key' => idempotency_key, **more }
  end

  def send_message(**changes)
    body = { recipient:, template: 'letter-ready', envelopes: { phone.uuid => seal }, **changes }
    post(
      '/api/agency/notifications',
      params: body.to_json,
      headers: headers('Content-Type' => 'application/json'),
    )
  end

  def fetch_keys(recipient: self.recipient)
    get("/api/agency/recipients/#{recipient}/keys", headers:)
  end

  it 'delivers words that only the phone can read' do
    fetch_keys

    expect(response.status).to eq(200)
    expect(response.parsed_body['recipient']).to eq(recipient)
    device = response.parsed_body['devices'].sole
    expect(device).to eq('id' => phone.uuid, 'key' => public_jwk_for(phone_key).stringify_keys)

    send_message(
      envelopes: { device['id'] => seal(device_id: device['id'], key: device['key']) },
      reference: 'case-1',
    )

    expect(response.status).to eq(202)
    message = user.agency_messages.sole
    expect(response.parsed_body).to include(
      'id' => message.uuid,
      'state' => 'sent',
      'recipient' => recipient,
      'template' => 'letter-ready',
      'category' => 'status',
      'reference' => 'case-1',
    )
    expect(message.to_json).not_to include(words['text'])
    sealed = message.envelopes[phone.uuid]
    expect(open_sealed_envelope(sealed, private_key: phone_key, context: context_for(phone.uuid)))
      .to eq(words)
    expect(analytics).to have_logged_event(
      :agency_message_sent,
      success: true,
      issuer: sender.issuer,
      template: 'letter-ready',
      message_id: message.uuid,
      phones_count: 1,
      replayed: false,
    )
  end

  it 'answers a retry with the first message, and sends nothing twice' do
    body = { recipient:, template: 'letter-ready', envelopes: { phone.uuid => seal } }
    2.times { send_message(**body) }

    expect(response.status).to eq(200)
    expect(response.parsed_body['id']).to eq(user.agency_messages.sole.uuid)
  end

  it 'refuses a different request with a key that was used' do
    send_message
    send_message(reference: 'another')

    expect(response.status).to eq(422)
    expect(response.parsed_body).to eq('error' => 'idempotency_mismatch')
    expect(user.agency_messages.count).to eq(1)
  end

  it 'refuses words that are not sealed' do
    send_message(title: 'Your letter')

    expect(response.status).to eq(400)
    expect(response.parsed_body).to eq('error' => 'unsupported_field')
    expect(AgencyMessage.count).to eq(0)
  end

  {
    'another sender signed' => -> { seal(signing_key: new_sealing_key) },
    'is for another phone' => -> { seal(device_id: SecureRandom.uuid) },
    'is not an envelope' => -> { [1] },
  }.each do |description, envelope|
    it "refuses what #{description}" do
      send_message(envelopes: { phone.uuid => instance_exec(&envelope) })

      expect(response.status).to eq(400)
      expect(response.parsed_body).to eq('error' => 'bad_envelope')
      expect(AgencyMessage.count).to eq(0)
    end
  end

  it 'refuses a reference that is not a short string' do
    [5, '', 'two words', 'a' * 65].each do |reference|
      send_message(reference:)

      expect(response.status).to eq(400)
      expect(response.parsed_body).to eq('error' => 'bad_reference')
    end
  end

  it 'leaves out a phone that was removed after the agency asked for the keys' do
    send_message(envelopes: { phone.uuid => seal, SecureRandom.uuid => seal })

    expect(response.status).to eq(202)
    expect(user.agency_messages.sole.envelopes.keys).to eq([phone.uuid])
  end

  it 'limits how many messages one person gets in a day' do
    max = IdentityConfig.store.agency_messages_max_per_day
    create_list(:agency_message, max, user:, issuer: sender.issuer)
    send_message

    expect(response.status).to eq(429)
    expect(response.parsed_body).to eq('error' => 'quota')
  end

  context 'when the person turned on alerts' do
    before do
      allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(true)
      AppPush::TestAdapter.deliveries.clear
      create(:app_push_device, user:, previews: true)
    end

    it 'tells their phone once that there is a message, and not who sent it' do
      body = { recipient:, template: 'letter-ready', envelopes: { phone.uuid => seal } }
      2.times { send_message(**body) }

      expect(AppPush::TestAdapter.deliveries.sole.message).to have_attributes(
        kind: 'agency_message',
        id: user.agency_messages.sole.uuid,
        body: t('app_push.agency_message'),
      )
    end

    it 'does not alert them of a message that no phone can open' do
      phone.destroy!
      send_message

      expect(response.status).to eq(202)
      expect(AppPush::TestAdapter.deliveries).to be_empty
    end
  end

  it 'does not tell an agency that a person turned its messages off' do
    phone.destroy!
    fetch_keys
    no_phone = response.parsed_body

    user.identities.update_all(deleted_at: Time.zone.now)
    fetch_keys

    expect(no_phone).to eq('recipient' => recipient, 'devices' => [])
    expect(response.parsed_body).to eq(no_phone)

    send_message(envelopes: {})

    expect(response.status).to eq(202)
    expect(response.parsed_body['state']).to eq('undelivered')
  end

  it "does not accept another agency's identifier for the same person" do
    other = create(:agency_identity, user:).uuid

    fetch_keys(recipient: other)
    expect(response.status).to eq(404)

    send_message(recipient: other)
    expect(response.status).to eq(404)
    expect(response.parsed_body).to eq('error' => 'unknown_recipient')
  end

  it "does not show a phone's key for another agency" do
    create(:agency_message_device, user:)
    fetch_keys

    expect(response.parsed_body['devices'].pluck('id')).to eq([phone.uuid])
  end

  it 'shows an agency its own message, and no other' do
    message = create(:agency_message, user:, issuer: sender.issuer)
    get("/api/agency/notifications/#{message.uuid}", headers:)
    expect(response.parsed_body).to include('id' => message.uuid, 'state' => 'sent')

    get("/api/agency/notifications/#{create(:agency_message, user:).uuid}", headers:)
    expect(response.status).to eq(404)
  end

  context 'with a token for something else' do
    let(:scope) { 'records:read' }

    it 'refuses the request' do
      send_message

      expect(response.status).to eq(401)
      expect(response.headers['WWW-Authenticate']).to include('scope="messages"')
      expect(AgencyMessage.count).to eq(0)
    end
  end

  it 'refuses a system that is not registered to send messages' do
    allow(IdentityConfig.store).to receive(:agency_messages_senders).and_return({})
    fetch_keys

    expect(response.status).to eq(401)
  end

  it 'is not found with the feature off' do
    allow(IdentityConfig.store).to receive(:agency_messages_enabled).and_return(false)
    fetch_keys

    expect(response.status).to eq(404)
  end
end
