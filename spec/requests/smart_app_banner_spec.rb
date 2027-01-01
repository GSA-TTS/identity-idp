require 'rails_helper'

RSpec.describe 'App banner on the sign-in page' do
  let(:banner) { 'name="apple-itunes-app"' }

  it 'is off by default' do
    get new_user_session_path

    expect(response.body).not_to include(banner)
  end

  it 'is in the page once there is an App Store ID' do
    allow(IdentityConfig.store).to receive(:native_app_ios_app_store_id).and_return('1234567890')

    get new_user_session_path

    expect(response.body).to include(banner)
  end
end
