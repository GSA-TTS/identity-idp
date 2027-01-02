require 'rails_helper'

RSpec.describe Idv::ForgotPasswordController do
  describe 'before_actions' do
    it 'includes before_actions from IdvSessionConcern' do
      expect(subject).to have_actions(:before, :redirect_unless_sp_requested_verification)
    end
  end

  describe '#new' do
    before do
      stub_sign_in(create(:user))
      stub_analytics
    end

    it 'tracks the event in analytics when referer is nil' do
      get :new

      expect(@analytics).to have_logged_event('IdV: forgot password visited')
    end
  end

  describe '#update' do
    let(:user) { create(:user) }

    before do
      stub_sign_in(user)
      stub_attempts_tracker
      stub_analytics
    end

    it 'tracks appropriate events' do
      expect(@attempts_api_tracker).to receive(:forgot_password_email_sent).with(
        email: user.email,
        user_id: user.uuid,
      )
      post :update

      expect(@analytics).to have_logged_event('IdV: forgot password confirmed')
    end
  end

  context 'when the account has no email address' do
    let(:user) { create(:user, email: nil) }

    before { stub_sign_in(user) }

    it 'goes to set a new password, since a link to reset it has nowhere to go' do
      get :new

      expect(response).to redirect_to(manage_password_url)
      expect(controller.user_session[:creating_password_for_idv]).to eq(true)
    end

    it 'does the same, and stays signed in, when asked to send the link' do
      post :update

      expect(response).to redirect_to(manage_password_url)
      expect(controller.user_session[:creating_password_for_idv]).to eq(true)
      expect(controller.current_user).to eq(user)
      expect_delivered_email_count(0)
    end
  end
end
