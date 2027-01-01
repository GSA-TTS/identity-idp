require 'rails_helper'

RSpec.describe Api::Internal::App::MessageDevicesController do
  let(:user) { create(:user, :fully_registered) }
  let(:enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:agency_messages_enabled).and_return(enabled)
    stub_analytics
    stub_sign_in(user) if user
  end

  describe '#create' do
    let(:agency) { register_message_sender(user:).issuer }
    let(:key) { public_jwk_for(new_sealing_key) }

    subject(:response) { post :create, params: { agency:, key: }, as: :json }

    it 'registers the phone and answers with the name the agency will use for it' do
      expect(response.status).to eq(201)

      device = user.agency_message_devices.sole
      expect(device.issuer).to eq(agency)
      expect(device.public_key).to eq(key.stringify_keys)
      expect(response.parsed_body).to eq('device_id' => device.uuid)
      expect(@analytics).to have_logged_event(
        :agency_message_device_registered,
        success: true,
        issuer: agency,
        device_id: device.uuid,
      )
    end

    it 'includes the CSRF token in the response headers' do
      expect(response.headers['X-CSRF-Token']).to be_kind_of(String)
    end

    context 'with a private key' do
      let(:key) { { **super(), d: 'secret' } }

      it 'keeps only the public half' do
        expect(response.status).to eq(201)
        expect(user.agency_message_devices.sole.public_key.keys).to match_array(%w[kty crv x y])
      end
    end

    context 'with something that is not a key' do
      let(:key) { 'key' }

      it 'refuses it' do
        expect(response.status).to eq(422)
        expect(response.parsed_body).to eq('error' => 'invalid_key')
        expect(user.agency_message_devices).to be_empty
        expect(@analytics).to have_logged_event(
          :agency_message_device_registered,
          success: false,
          error_details: { key: { invalid: true } },
          issuer: agency,
        )
      end
    end

    context 'when the last sign-in is not recent' do
      before { expire_reauthn_window }

      it 'answers unauthorized and registers nothing' do
        expect(response.status).to eq(401)
        expect(response.parsed_body).to eq('error' => 'Unauthorized')
        expect(user.agency_message_devices).to be_empty
      end
    end

    context 'before the second factor' do
      before { stub_sign_in_before_2fa(user) }

      it 'answers unauthorized' do
        expect(response.status).to eq(401)
        expect(user.agency_message_devices).to be_empty
      end
    end

    context 'when signed out' do
      let(:user) { nil }
      let(:agency) { register_message_sender.issuer }

      it 'answers unauthorized' do
        expect(response.status).to eq(401)
        expect(AgencyMessageDevice.count).to eq(0)
      end
    end

    context 'with the feature off' do
      let(:enabled) { false }

      it 'is not found' do
        expect(response.status).to eq(404)
        expect(user.agency_message_devices).to be_empty
      end
    end
  end

  describe '#destroy' do
    let(:device) { create(:agency_message_device, user:) }

    subject(:response) { delete :destroy, params: { id: device.uuid }, as: :json }

    it 'removes the phone' do
      expect(response.status).to eq(204)
      expect(user.agency_message_devices).to be_empty
      expect(@analytics).to have_logged_event(
        :agency_message_device_removed,
        issuer: device.issuer,
        device_id: device.uuid,
      )
    end

    context "with another person's phone" do
      let(:device) { create(:agency_message_device) }

      it 'is not found and leaves it alone' do
        expect(response.status).to eq(404)
        expect(AgencyMessageDevice.exists?(device.id)).to eq(true)
      end
    end
  end
end
