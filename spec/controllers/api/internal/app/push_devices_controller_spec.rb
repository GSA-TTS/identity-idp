require 'rails_helper'

RSpec.describe Api::Internal::App::PushDevicesController do
  let(:user) { create(:user, :fully_registered) }
  let(:enabled) { true }
  let(:token) { SecureRandom.hex(32) }

  subject(:response_body) { JSON.parse(response.body, symbolize_names: true) }

  before do
    allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(enabled)
    stub_analytics
    stub_sign_in(user) if user
  end

  describe '#update' do
    let(:params) { { platform: 'ios', token:, environment: 'production', kinds: %w[sign_in] } }

    before { request.headers['Content-Type'] = 'application/json' }

    it 'registers the phone and answers with what it will be sent' do
      put :update, params:, as: :json

      expect(response.status).to eq(200)
      expect(response_body).to eq(registered: true, kinds: %w[sign_in], previews: false)
      expect(user.app_push_devices.sole.token).to eq(token)
      expect(@analytics).to have_logged_event(
        :app_push_device_registered,
        success: true,
        platform: 'ios',
        environment: 'production',
        kinds: %w[sign_in],
        previews: false,
        replaced: false,
      )
    end

    it 'remembers which known device the phone is' do
      device = create(:device, user:)
      cookies[:device] = device.cookie_uuid
      put :update, params:, as: :json

      expect(user.app_push_devices.sole.device).to eq(device)
    end

    it 'includes the CSRF token in the response headers' do
      put :update, params:, as: :json

      expect(response.headers['X-CSRF-Token']).to be_kind_of(String)
    end

    it 'turns previews on only for true' do
      put :update, params: { **params, previews: 'yes' }, as: :json
      expect(user.app_push_devices.sole.previews).to eq(false)

      put :update, params: { **params, previews: true }, as: :json
      expect(user.app_push_devices.sole.previews).to eq(true)
    end

    it 'refuses a phone it cannot use' do
      put :update, params: { **params, kinds: 'sign_in' }, as: :json

      expect(response.status).to eq(422)
      expect(response_body).to eq(error: 'invalid_device')
      expect(@analytics).to have_logged_event(
        :app_push_device_registered,
        hash_including(success: false, error_details: { kinds: { blank: true } }),
      )
    end

    it 'refuses a token that is not text' do
      put :update, params: { **params, token: { a: 'b' } }, as: :json

      expect(response.status).to eq(422)
    end

    context 'when signed out' do
      let(:user) { nil }

      it 'answers unauthorized and registers nothing' do
        put :update, params:, as: :json

        expect(response.status).to eq(401)
        expect(response_body).to eq(error: 'Unauthorized')
        expect(AppPushDevice.count).to eq(0)
      end
    end

    context 'before the second factor' do
      before { stub_sign_in_before_2fa(user) }

      it 'answers unauthorized' do
        put :update, params:, as: :json

        expect(response.status).to eq(401)
        expect(AppPushDevice.count).to eq(0)
      end
    end

    context 'when the session has reached its maximum length' do
      before { allow(controller).to receive(:session_total_duration_expired?).and_return(true) }

      it 'answers unauthorized' do
        put :update, params:, as: :json

        expect(response.status).to eq(401)
      end
    end

    context 'with the feature off' do
      let(:enabled) { false }

      it 'is not found' do
        put :update, params:, as: :json

        expect(response).to be_not_found
        expect(AppPushDevice.count).to eq(0)
      end
    end
  end

  describe '#destroy' do
    let!(:push_device) { create(:app_push_device, user: user || create(:user), token:) }

    it 'removes the phone' do
      delete :destroy, params: { token: }, as: :json

      expect(response.status).to eq(200)
      expect(response_body).to eq(registered: false)
      expect(AppPushDevice.exists?(push_device.id)).to eq(false)
      expect(@analytics).to have_logged_event(:app_push_device_removed, count: 1, source: 'app')
    end

    it 'gives the same answer for a token it does not know' do
      delete :destroy, params: { token: SecureRandom.hex(32) }, as: :json

      expect(response.status).to eq(200)
      expect(response_body).to eq(registered: false)
      expect(AppPushDevice.exists?(push_device.id)).to eq(true)
    end

    it 'leaves another account’s phone alone' do
      other = create(:app_push_device)
      delete :destroy, params: { token: other.token }, as: :json

      expect(response_body).to eq(registered: false)
      expect(AppPushDevice.exists?(other.id)).to eq(true)
    end

    context 'when signed out' do
      let(:user) { nil }

      it 'answers unauthorized and removes nothing' do
        delete :destroy, params: { token: }, as: :json

        expect(response.status).to eq(401)
        expect(AppPushDevice.exists?(push_device.id)).to eq(true)
      end
    end

    context 'with the feature off' do
      let(:enabled) { false }

      it 'is not found' do
        delete :destroy, params: { token: }, as: :json

        expect(response).to be_not_found
      end
    end
  end
end
