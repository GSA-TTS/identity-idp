require 'rails_helper'

# Registers a phone for alerts, then signs in to the same account from a browser.
RSpec.describe 'an alert about a sign-in' do
  let(:user) { user_with_2fa }

  before do
    allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(true)
    AppPush::TestAdapter.deliveries.clear
    # A minute ago, because the database gives the phone the time this example's transaction began
    travel_to(1.minute.ago) { sign_in_user(user) }
    put '/api/internal/app/push_device',
        params: { platform: 'ios', token: SecureRandom.hex(32), kinds: AppPushDevice::KINDS },
        as: :json
    expect(response).to have_http_status(:ok)
  end

  def alerts
    AppPush::TestAdapter.deliveries.map(&:message)
  end

  def activity
    get '/api/internal/app/notices', as: :json
    response.parsed_body
  end

  it 'reaches the phone when someone signs in somewhere else, and names the line it is about' do
    expect(alerts).to be_empty

    phone = integration_session
    reset!
    sign_in_user(user)

    expect(alerts.sole).to have_attributes(
      kind: 'sign_in', badge: 1, body: 'New sign-in to your account.',
    )

    # An account is signed in one place at a time, so the app has to ask the person to sign in
    @integration_session = phone
    expect(activity).to_not include('notices')
    expect(response).to have_http_status(:unauthorized)
    sign_in_user(user)

    expect(activity['notices'].map { |notice| notice['kind'] }).to all eq('sign_in')
    expect(activity['notices'].second['id']).to eq(alerts.sole.id)
    expect(activity['unread']).to eq(2)

    post '/api/internal/app/notices/seen', as: :json
    expect(activity['unread']).to eq(0)
  end

  it 'does not reach the phone itself when it signs in again after its session ended' do
    cookies.delete(APPLICATION_SESSION_COOKIE_KEY)
    sign_in_user(user)

    expect(user.events.where(event_type: :sign_in_after_2fa).count).to eq(2)
    expect(user.app_push_devices.count).to eq(1)
    expect(alerts).to be_empty
  end
end
