require 'rails_helper'

# The phone's side, through a real session: the app keeps the session cookie as a browser does, and
# takes the CSRF token from the response headers. The passkey makes real signatures.
RSpec.describe 'approving a sign-in on a computer, in the app' do
  let(:user) { create(:user, :fully_registered, sign_in_approval_enabled_at: 1.day.ago) }
  let!(:passkey) { FakePasskey.new(user:) }
  let(:service) { create(:service_provider, friendly_name: 'Benefits') }
  let(:device) { create(:device, user:) }
  let!(:approval_request) { SignInApprovalRequest.start!(user:, device:, issuer: service.issuer) }
  let(:analytics) { FakeAnalytics.new }

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before do
    allow(IdentityConfig.store).to receive(:sign_in_approval_enabled).and_return(true)
    allow_any_instance_of(Api::Internal::App::SignInApprovalsController)
      .to receive(:analytics).and_return(analytics)
    sign_in_user(user)
    ActionController::Base.allow_forgery_protection = true
  end

  def look
    get '/api/internal/app/sign_in_approval', headers: { 'Accept' => 'application/json' }
    response.parsed_body
  end

  def write(method, path = '', params = {})
    look
    public_send(
      method,
      "/api/internal/app/sign_in_approval#{path}",
      params:, headers: { 'X-CSRF-Token' => response.headers['X-CSRF-Token'] }, as: :json,
    )
    response.parsed_body
  end

  # Signs what the server offered, as the phone's passkey API does.
  def approve(number: approval_request.number, offer: look.dig('request', 'public_key'))
    assertion = passkey.assertion(challenge: offer['challenge'])
      .transform_values { |base64| base64.tr('+/', '-_').delete('=') }
    write(
      :post, "/#{approval_request.uuid}/approve",
      number:,
      credential: {
        id: assertion[:credential_id],
        response: {
          authenticatorData: assertion[:authenticator_data],
          clientDataJSON: assertion[:client_data_json],
          signature: assertion[:signature],
        },
      }
    )
  end

  it 'shows what is asking, and never the number' do
    expect(look).to eq(
      'enabled' => true,
      'request' => {
        'id' => approval_request.uuid,
        'service' => 'Benefits',
        'browser' => device.decorate.nice_name,
        'location' => device.decorate.last_location,
        'requested_at' => approval_request.created_at.as_json,
        'expires_at' => approval_request.expires_at.as_json,
        'public_key' => {
          'challenge' => approval_request.webauthn_challenge,
          'rpId' => IdentityConfig.store.domain_name,
          'allowCredentials' => [
            {
              'type' => 'public-key',
              'id' => passkey.configuration.credential_id.tr('+/', '-_').delete('='),
            },
          ],
          'userVerification' => 'required',
        },
      },
    )
    expect(response.body).not_to include(approval_request.number)
  end

  it 'approves with the number and a passkey' do
    expect(approve).to eq('status' => 'approved')
    expect(response.status).to eq(200)
    expect(approval_request.reload.complete!).to eq(true)
    expect(look['request']).to be_nil
    expect(analytics).to have_logged_event(
      :sign_in_approval_answered,
      hash_including(answer: 'approve', success: true, issuer: service.issuer),
    )
  end

  it 'says how many tries are left after a wrong number, and ends the request after the last' do
    wrong = approval_request.number == '000000' ? '000001' : '000000'

    expect(approve(number: wrong)).to eq(
      'error' => 'wrong_number', 'status' => 'pending', 'tries_left' => 2,
    )
    approve(number: wrong)
    expect(approve(number: wrong)).to eq(
      'error' => 'wrong_number', 'status' => 'failed', 'tries_left' => 0,
    )
    expect(response.status).to eq(422)
  end

  it 'refuses a credential that is missing or is not one' do
    odd = [nil, 'text', { id: '%', response: 'text' }, { response: { signature: [1] } }]
    odd.each do |credential|
      params = { number: approval_request.number, credential: }
      expect(write(:post, "/#{approval_request.uuid}/approve", params)['error'])
        .to eq('passkey_invalid')
    end
    expect(approval_request.reload.pending?).to eq(true)
  end

  it 'denies' do
    expect(write(:post, "/#{approval_request.uuid}/deny")).to eq('status' => 'denied')
    expect(approval_request.reload.complete!).to eq(false)
    expect(analytics).to have_logged_event(
      :sign_in_approval_answered,
      answer: 'deny',
      success: true,
      issuer: service.issuer,
    )
  end

  it "does not find another person's request" do
    other = SignInApprovalRequest.start!(user: create(:user))
    write(:post, "/#{other.uuid}/deny")

    expect(response.status).to eq(404)
    expect(other.reload.pending?).to eq(true)
  end

  it 'refuses an answer without the CSRF token' do
    post "/api/internal/app/sign_in_approval/#{approval_request.uuid}/deny", as: :json

    expect(approval_request.reload.pending?).to eq(true)
  end

  describe 'turning it on and off' do
    it 'ends a waiting request when it is turned off' do
      expect(write(:put, '', enabled: false)).to eq('enabled' => false, 'request' => nil)
      expect(approval_request.reload.cancelled?).to eq(true)
      expect(user.events.pluck(:event_type)).to include('sign_in_approval_disabled')
      expect(analytics).to have_logged_event(:sign_in_approval_setting_changed, enabled: false)
    end

    it 'turns on for an account with a passkey on a phone' do
      user.update!(sign_in_approval_enabled_at: nil)
      expect(look).to eq('enabled' => false, 'request' => nil)

      expect(PushNotification::HttpPush).to receive(:deliver)
        .with(PushNotification::RecoveryInformationChangedEvent.new(user:))
      expect(write(:put, '', enabled: true)['enabled']).to eq(true)
      expect(user.events.pluck(:event_type)).to include('sign_in_approval_enabled')
    end

    it 'does not turn on without one' do
      user.update!(sign_in_approval_enabled_at: nil)
      passkey.configuration.destroy!

      expect(write(:put, '', enabled: true)).to eq('error' => 'no_passkey')
      expect(user.reload.sign_in_approval_enabled_at).to be_nil
    end

    it 'needs a recent sign-in' do
      travel((IdentityConfig.store.reauthn_window + 1).seconds) do
        allow(User).to receive(:timeout_in).and_return(1.day)
        write(:put, '', enabled: false)
      end

      expect(response.status).to eq(401)
      expect(user.reload.sign_in_approval_enabled_at).to be_present
    end
  end

  it 'answers unauthorized when signed out' do
    reset!
    look

    expect(response.status).to eq(401)
  end

  it 'is not found with the feature off' do
    allow(IdentityConfig.store).to receive(:sign_in_approval_enabled).and_return(false)
    look

    expect(response.status).to eq(404)
  end
end
