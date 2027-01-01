require 'rails_helper'

RSpec.describe Api::Internal::App::MessageAgenciesController do
  let(:user) { create(:user, :fully_registered) }
  let(:enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:agency_messages_enabled).and_return(enabled)
    stub_sign_in(user) if user
  end

  describe '#index' do
    subject(:response) { get :index, format: :json }

    it 'lists the agencies the person can turn on' do
      signing_key = new_sealing_key
      sender = register_message_sender(user:, signing_key:)
      register_message_sender

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        'agencies' => [
          {
            'id' => sender.issuer,
            'name' => sender.agency.name,
            'key' => public_jwk_for(signing_key).stringify_keys,
          },
        ],
      )
    end

    it 'includes the CSRF token in the response headers' do
      expect(response.headers['X-CSRF-Token']).to be_kind_of(String)
    end

    context 'when the session has reached its longest length' do
      before do
        controller.user_session[:created_at] =
          (IdentityConfig.store.session_total_duration_timeout_in_minutes + 1).minutes.ago
      end

      it 'answers unauthorized' do
        expect(response.status).to eq(401)
      end
    end

    context 'before the second factor' do
      before { stub_sign_in_before_2fa(user) }

      it 'answers unauthorized' do
        expect(response.status).to eq(401)
        expect(response.parsed_body).to eq('error' => 'Unauthorized')
      end
    end

    context 'when signed out' do
      let(:user) { nil }

      it 'answers unauthorized' do
        expect(response.status).to eq(401)
      end
    end

    context 'with the feature off' do
      let(:enabled) { false }

      it 'is not found' do
        expect(response.status).to eq(404)
      end
    end
  end
end
