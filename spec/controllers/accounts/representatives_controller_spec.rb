require 'rails_helper'

RSpec.describe Accounts::RepresentativesController do
  let(:person) { create(:user, :proofed) }
  let(:service) { register_representative_service }
  let(:issuer) { service.issuer }

  before do
    create(:service_provider_identity, user: person, service_provider_record: service)
    stub_analytics
    stub_sign_in(person)
    unlock_name
  end

  # What signing in with a password does
  def unlock_name
    Pii::Cacher.new(person, controller.user_session)
      .save_decrypted_pii({ first_name: 'Jordan', last_name: 'Rivera' }, person.active_profile.id)
  end

  describe '#new' do
    it 'asks for the code' do
      get :new

      expect(response).to render_template(:new)
    end

    context 'when the person signed in without their password' do
      def unlock_name; end

      it 'asks for the password first, and then comes back' do
        get :new

        expect(response).to redirect_to(capture_password_url)
        expect(controller.user_session[:stored_location]).to eq(new_account_representative_url)
      end
    end

    it 'is not found with the feature off' do
      allow(IdentityConfig.store).to receive(:representatives_enabled).and_return(false)
      get :new

      expect(response).to be_not_found
    end
  end

  describe '#create' do
    let!(:grant) { create(:representative_grant, issuer:, code: 'ABCD2345') }

    it 'goes on to what the code is for' do
      post :create, params: { code: 'abcd-2345' }

      expect(response).to redirect_to(account_representative_approval_url)
      expect(controller.user_session[:representative_code]).to eq('abcd-2345')
      expect(@analytics).to have_logged_event(
        :representative_grant_code_entered,
        success: true,
        issuer:,
        grant_id: grant.uuid,
      )
    end

    context 'with a wrong code' do
      render_views

      it 'says so and asks again' do
        post :create, params: { code: 'ABCD2346' }

        expect(response.body).to include(
          ERB::Util.html_escape(t('representatives.errors.unknown_code')),
        )
        expect(controller.user_session[:representative_code]).to be_nil
      end
    end

    context 'when the person has not verified their identity' do
      let(:person) { create(:user, :fully_registered) }

      def unlock_name; end

      it 'says so' do
        post :create, params: { code: 'ABCD2345' }

        expect(assigns(:error_message)).to eq(
          t('representatives.errors.not_verified', app_name: APP_NAME),
        )
      end
    end
  end

  describe '#destroy' do
    it 'ends what the representative can do' do
      grant = create(:representative_grant, :approved, person:, issuer:)
      delete :destroy, params: { id: grant.uuid }

      expect(response).to redirect_to(account_connected_services_url)
      expect(grant.reload.active?).to eq(false)
      expect(person.events.pluck(:event_type)).to include('representative_removed')
      expect(@analytics).to have_logged_event(
        :representative_grant_ended,
        issuer:,
        grant_id: grant.uuid,
        ended_by: 'person',
      )
    end

    it "leaves another person's representative alone" do
      grant = create(:representative_grant, :approved, issuer:)
      delete :destroy, params: { id: grant.uuid }

      expect(response).to redirect_to(account_connected_services_url)
      expect(grant.reload.active?).to eq(true)
    end
  end
end
