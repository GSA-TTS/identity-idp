require 'rails_helper'

# What the app does, through a real session: it keeps the session and device cookies as a browser
# does, and takes the CSRF token from the response headers.
RSpec.describe 'registering a phone for account alerts' do
  let(:user) { user_with_2fa }
  let(:token) { SecureRandom.hex(32) }
  let(:body) { { platform: 'ios', token:, kinds: %w[sign_in account_change], previews: false } }

  around do |example|
    original = ActionController::Base.allow_forgery_protection
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before do
    allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(true)
    sign_in_user(user)
    ActionController::Base.allow_forgery_protection = true
  end

  def csrf_token
    put '/api/internal/sessions', as: :json, headers: { 'X-CSRF-Token' => page_csrf_token }
    response.headers['X-CSRF-Token']
  end

  def page_csrf_token
    get account_path
    Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')['content']
  end

  it 'registers the phone as the known device it signed in from, and drops it at sign-out' do
    headers = { 'X-CSRF-Token' => csrf_token }
    put('/api/internal/app/push_device', params: body, headers:, as: :json)

    expect(response.status).to eq(200)
    expect(response.parsed_body).to eq(
      'registered' => true, 'kinds' => %w[sign_in account_change], 'previews' => false,
    )
    push_device = user.app_push_devices.sole
    expect(push_device.device).to eq(user.devices.sole)

    delete(logout_path, headers:)

    expect(user.app_push_devices.reload).to be_empty
  end

  it 'refuses a request without the CSRF token' do
    put '/api/internal/app/push_device', params: body, as: :json

    expect(response.status).not_to eq(200)
    expect(user.app_push_devices).to be_empty
  end

  it 'keeps the phone registered when the session ends by itself' do
    put '/api/internal/app/push_device',
        params: body, headers: { 'X-CSRF-Token' => csrf_token }, as: :json

    travel(User.timeout_in + 1.minute) do
      put '/api/internal/app/push_device', params: body, as: :json
      expect(response.status).to eq(401)
    end

    expect(user.app_push_devices.sole.token).to eq(token)
  end
end
