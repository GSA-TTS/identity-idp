require 'rails_helper'

# The app's side of sealed messages, through a real session: it keeps the session cookie as a
# browser does, and takes the CSRF token from the response headers.
RSpec.describe 'reading messages from agencies in the app' do
  let(:user) { user_with_2fa }
  let(:sender) { register_message_sender(user:) }
  let(:envelopes) { { 'phone' => { 'ct' => 'sealed' } } }
  let!(:message) { create(:agency_message, user:, issuer: sender.issuer, envelopes:) }

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before do
    allow(IdentityConfig.store).to receive(:agency_messages_enabled).and_return(true)
    sign_in_user(user)
    ActionController::Base.allow_forgery_protection = true
  end

  def inbox(**params)
    get('/api/internal/app/messages', params:, headers: { 'Accept' => 'application/json' })
    response.parsed_body['messages']
  end

  def ack(state, id: message.uuid)
    inbox
    headers = { 'X-CSRF-Token' => response.headers['X-CSRF-Token'] }
    post("/api/internal/app/messages/#{id}/ack", params: { state: }, headers:, as: :json)
    response.status
  end

  it 'lists what waits for the person, newest first' do
    newer = create(:agency_message, user:, issuer: sender.issuer, created_at: 1.minute.from_now)
    create(:agency_message, user:, issuer: sender.issuer, expires_at: 1.minute.ago)
    create(:agency_message, issuer: sender.issuer)

    expect(inbox.pluck('id')).to eq([newer.uuid, message.uuid])
    expect(inbox.last).to eq(
      'id' => message.uuid,
      'agency' => sender.issuer,
      'recipient' => message.recipient,
      'category' => 'status',
      'template' => 'letter-ready',
      'title' => 'A letter is ready',
      'sent_at' => message.created_at.as_json,
      'expires_at' => message.expires_at.as_json,
      'envelopes' => envelopes,
    )
  end

  it "has the title in the person's language, or else in English" do
    expect(inbox(locale: 'es').sole['title']).to eq('Una carta está lista')
    expect(inbox(locale: 'fr').sole['title']).to eq('A letter is ready')
  end

  it 'hides the messages of an agency the person disconnected from' do
    user.identities.update_all(deleted_at: Time.zone.now)

    expect(inbox).to be_empty
  end

  it 'keeps a message that was fetched until it is opened, then deletes what was sealed' do
    expect(ack('delivered')).to eq(204)
    expect(message.reload).to have_attributes(state: 'delivered', envelopes:)
    expect(inbox.pluck('id')).to eq([message.uuid])

    expect(ack('opened')).to eq(204)
    expect(message.reload).to have_attributes(state: 'delivered', envelopes: {})
    expect(inbox).to be_empty
  end

  it 'refuses a state it does not know' do
    expect(ack('read')).to eq(422)
    expect(message.reload.state).to eq('sent')
  end

  it "does not find another person's message" do
    other = create(:agency_message, issuer: sender.issuer)

    expect(ack('opened', id: other.uuid)).to eq(404)
    expect(other.reload.envelopes).to be_present
  end

  it 'refuses a request without the CSRF token' do
    post "/api/internal/app/messages/#{message.uuid}/ack", params: { state: 'opened' }, as: :json

    expect(message.reload.envelopes).to eq(envelopes)
  end

  it 'answers unauthorized when signed out' do
    reset!

    inbox
    expect(response.status).to eq(401)
  end

  it 'is not found with the feature off' do
    allow(IdentityConfig.store).to receive(:agency_messages_enabled).and_return(false)
    inbox

    expect(response.status).to eq(404)
  end
end
