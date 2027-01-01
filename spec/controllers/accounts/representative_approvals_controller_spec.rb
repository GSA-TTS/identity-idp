require 'rails_helper'

RSpec.describe Accounts::RepresentativeApprovalsController do
  let(:person) { create(:user, :proofed) }
  let(:service) { register_representative_service(friendly_name: 'Benefits') }
  let(:issuer) { service.issuer }
  let(:representative_name) { 'Dana Cruz' }
  let(:code) { 'ABCD2345' }
  let!(:grant) do
    create(
      :representative_grant,
      issuer:,
      code: 'ABCD2345',
      representative_name:,
      scopes: %w[records:read records:file],
    )
  end

  before do
    create(:service_provider_identity, user: person, service_provider_record: service)
    stub_analytics
    stub_sign_in(person)
    Pii::Cacher.new(person, controller.user_session)
      .save_decrypted_pii({ first_name: 'Jordan', last_name: 'Rivera' }, person.active_profile.id)
    controller.user_session[:representative_code] = code
  end

  describe '#new' do
    context 'without a code' do
      let(:code) { nil }

      it 'asks for one' do
        get :new

        expect(response).to redirect_to(new_account_representative_url)
      end
    end

    it 'asks for the code again when the request has ended' do
      grant.end!
      get :new

      expect(response).to redirect_to(new_account_representative_url)
    end

    it 'asks for a second factor when the last one is not recent' do
      expire_reauthn_window
      get :new

      expect(response).to redirect_to(login_two_factor_options_path)
      expect(controller.user_session[:stored_location]).to eq(account_representative_approval_url)
    end

    context 'when the name that the representative verified has HTML in it' do
      let(:representative_name) { '<b>Dana</b> Cruz' }

      render_views

      it 'shows it as text' do
        get :new

        expect(response.body).to include('&lt;b&gt;Dana&lt;/b&gt; Cruz')
        expect(response.body).not_to include('<b>Dana</b>')
      end
    end
  end

  describe '#create' do
    it 'approves what is checked, and tells the person by email' do
      freeze_time do
        post :create, params: { scopes: { 'records:read' => '1' }, days: '90' }

        expect(grant.reload).to have_attributes(
          active?: true,
          person:,
          person_name: 'Jordan Rivera',
          scopes: %w[records:read],
          expires_at: be_within(1.second).of(90.days.from_now),
        )
      end

      expect(response).to redirect_to(account_connected_services_url)
      expect(controller.user_session).not_to have_key(:representative_code)
      expect(@analytics).to have_logged_event(
        :representative_grant_approved,
        success: true,
        issuer:,
        grant_id: grant.uuid,
        scopes: %w[records:read],
        days: 90,
      )
      event = person.events.where(event_type: :representative_added).sole
      expect(event.disavowal_token_fingerprint).to be_present
      expect_delivered_email(
        to: [person.email_addresses.first.email],
        subject: t('user_mailer.representative_added.subject', service: 'Benefits'),
      )
    end

    {
      { days: '90' } => 'unknown_scope',
      { scopes: { 'records:delete' => '1' }, days: '90' } => 'unknown_scope',
      { scopes: { 'records:read' => '1' } } => 'invalid_days',
    }.each do |params, error|
      it "approves nothing with #{params}" do
        post(:create, params:)

        expect(response).to render_template(:new)
        expect(assigns(:error_message)).to eq(t("representatives.errors.#{error}"))
        expect(grant.reload.waiting?).to eq(true)
      end
    end
  end
end
