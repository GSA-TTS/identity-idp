# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Idv::Incode::ErrorsController do
  include FlowPolicyHelper

  let(:user) { create(:user) }
  let(:incode_enabled) { true }

  before do
    stub_sign_in(user)
    stub_up_to(:hybrid_handoff, idv_session: subject.idv_session)
    allow(IdentityConfig.store).to receive(:incode_enabled).and_return(incode_enabled)
    stub_analytics
  end

  describe '#step_info' do
    it 'returns a valid StepInfo object' do
      expect(described_class.step_info).to be_valid
    end
  end

  describe 'before_actions' do
    it 'includes authentication before_action' do
      expect(subject).to have_actions(
        :before,
        :confirm_two_factor_authenticated,
      )
    end
  end

  describe '#show' do
    context 'when incode_enabled is false' do
      let(:incode_enabled) { false }

      it 'renders not found' do
        get :show

        expect(response).to have_http_status(:not_found)
      end
    end

    context 'when user is not rate limited' do
      before do
        RateLimiter.new(user:, rate_limit_type: :idv_doc_auth).increment!
      end

      it 'renders the error retry page with remaining attempts and try again path' do
        get :show

        expect(response).to render_template(:show)
        expect(assigns(:remaining_submit_attempts)).to eq(
          RateLimiter.max_attempts(:idv_doc_auth) - 1,
        )
        expect(assigns(:try_again_path)).to eq(idv_incode_document_capture_path)
      end
    end

    context 'when user is rate limited' do
      before do
        RateLimiter.new(user:, rate_limit_type: :idv_doc_auth).increment_to_limited!
      end

      it 'redirects to the rate limited page' do
        get :show

        expect(response).to redirect_to(idv_session_errors_rate_limited_url)
      end
    end
  end
end
