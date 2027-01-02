require 'rails_helper'

RSpec.describe Api::Internal::App::NoticesController do
  let(:user) { create(:user, :fully_registered) }
  let(:enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(enabled)
    stub_analytics
  end

  describe '#index' do
    subject(:action) { get :index, format: :json }

    it 'lists account activity' do
      stub_sign_in(user)
      create(:app_push_device, user:, created_at: 1.hour.ago)
      create(:event, user:, event_type: :password_changed)

      action

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to match(
        'notices' => [
          a_hash_including('kind' => 'account_change', 'text' => 'Password changed'),
        ],
        'unread' => 1,
      )
      expect(response.headers['X-CSRF-Token']).to be_present
    end

    it 'logs how many lines there were, and nothing in them' do
      stub_sign_in(user)
      create(:event, user:, event_type: :password_changed)

      action

      expect(@analytics).to have_logged_event(
        :app_notices_visited, notice_count: 1, unread_count: 0
      )
    end

    context 'when signed out' do
      it 'answers unauthorized' do
        action

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'before the second factor' do
      it 'answers unauthorized' do
        stub_sign_in_before_2fa(user)

        action

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'with the feature off' do
      let(:enabled) { false }

      it 'is not found' do
        stub_sign_in(user)

        action

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe '#seen' do
    subject(:action) { post :seen, format: :json }

    it 'leaves nothing unread' do
      stub_sign_in(user)
      create(:app_push_device, user:, created_at: 1.hour.ago)
      create(:event, user:, event_type: :password_changed)

      expect { action }.to change { AppNotices.new(user.reload).unread_count }.from(1).to(0)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('unread' => 0)
    end

    it 'answers unauthorized when signed out' do
      action

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
