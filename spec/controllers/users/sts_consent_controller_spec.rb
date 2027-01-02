require 'rails_helper'

RSpec.describe Users::StsConsentController do
  let(:user) { create(:user, :fully_registered) }
  let(:sp) { create(:service_provider) }
  let(:issuer) { sp.issuer }
  let(:sp_request_url) { 'http://example.com/request/url' }
  let(:sp_request_id) { '123abc' }
  let(:target_sp) { create(:service_provider) }
  let(:target_issuer) { target_sp.issuer }
  let(:actor_issuer) { 'urn:gov:gsa:openidconnect:sp:actor' }
  let(:resource) { 'https://state.example.gov/api/receive-token' }
  let(:other_resource) { 'https://state.example.gov/api/other-token' }
  let(:request_resource) { resource }
  let(:sp_session) do
    {
      issuer:,
      request_url: sp_request_url,
      request_id: sp_request_id,
      sts_target_issuer: target_issuer,
      sts_actor_issuer: actor_issuer,
      sts_resource: request_resource,
    }
  end
  let(:token_exchange_enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:token_exchange_enabled)
      .and_return(token_exchange_enabled)
    create(:sts_resource, issuer: target_issuer, uri: resource)
    create(:sts_resource, issuer: target_issuer, uri: other_resource)
    stub_analytics
    stub_sign_in(user)
    controller.session[:sp] = sp_session
  end

  describe '#new' do
    before { get :new, params: { resource: } }
    it 'renders for a signed in user with an SP in session' do
      expect(response).to render_template(:new)
      expect(@analytics).to have_logged_event(
        :sts_consent_visited,
        actor_issuer:,
        target_issuer:,
      )
    end

    context 'when there is no STS resource in the sp session' do
      let(:request_resource) { nil }
      it 'redirects for a user without an STS resource' do
        expect(response).to redirect_to(account_url)
      end
    end

    context 'when there the STS resource is a blank string' do
      let(:request_resource) { '' }
      it 'redirects redirects to the account view' do
        expect(response).to redirect_to(account_url)
      end
    end

    context 'for a user without an sp request' do
      let(:sp_session) { {} }
      it 'redirects to the account view' do
        expect(response).to redirect_to(account_url)
      end
    end

    context 'when token exchange is disabled' do
      let(:token_exchange_enabled) { false }

      it 'redirects to the account page' do
        expect(response).to redirect_to(account_url)
      end
    end
  end

  describe '#create' do
    context 'when consent is given' do
      it 'persists consent and redirects to the sp request url' do
        expect do
          post :create, params: { sts_consent_form: { consent_given: 'consented' } }
        end.to change { UserConsentSts.count }.by(1)

        consent = UserConsentSts.last
        expect(consent.user).to eq(user)
        expect(consent.target_issuer).to eq(target_issuer)
        expect(consent.actor_issuer).to eq(actor_issuer)

        expect(response).to redirect_to(sp_request_url)
        expect(@analytics).to have_logged_event(
          :sts_consent_submitted,
          success: true,
          actor_issuer:,
          target_issuer:,
        )
      end

      it 'sends a consent notification email to all confirmed emails on the account' do
        create(:email_address, user:, email: 'second@example.com')
        create(:email_address, user:, email: 'third@example.com')
        create(:email_address, :unconfirmed, user:, email: 'unconfirmed@example.com')

        confirmed_emails = user.confirmed_email_addresses.map(&:email)
        expect(confirmed_emails).to match_array(
          [user.email, 'second@example.com', 'third@example.com'],
        )

        expect do
          post :create, params: { sts_consent_form: { consent_given: 'consented' } }
        end.to change { ActionMailer::Base.deliveries.count }.by(confirmed_emails.count)

        subject = t(
          'user_mailer.sts_consent_granted.subject',
          actor_name: actor_issuer,
          target_name: target_sp.friendly_name,
        )
        recipients = ActionMailer::Base.deliveries.flat_map(&:to)
        expect(recipients).to match_array(confirmed_emails)

        confirmed_emails.each do |email|
          expect_delivered_email(to: [email], subject:)
        end

        expect_email_not_delivered(to: 'unconfirmed@example.com')
      end

      it 'creates a disavowable user event' do
        expect do
          post :create, params: { sts_consent_form: { consent_given: 'consented' } }
        end.to change { user.events.where(event_type: :sp_user_consent_granted).count }.by(1)
      end

      context 'when the target and actor issuers resolve to registered service providers' do
        let(:target_sp) { create(:service_provider, friendly_name: 'MyTravelGov') }
        let!(:actor_sp) do
          create(:service_provider, issuer: actor_issuer, friendly_name: 'America.gov')
        end

        it 'uses the service provider friendly names in the email subject' do
          post :create, params: { sts_consent_form: { consent_given: 'consented' } }

          expect_delivered_email(
            subject: t(
              'user_mailer.sts_consent_granted.subject',
              actor_name: 'America.gov',
              target_name: 'MyTravelGov',
            ),
          )
        end
      end
    end

    context 'when consent is not given' do
      it 'does not persist consent and re-renders the form' do
        expect do
          post :create, params: { sts_consent_form: { consent_given: '' } }
        end.not_to change { UserConsentSts.count }

        expect(response).to render_template(:new)
        expect(@analytics).to have_logged_event(
          :sts_consent_submitted,
          success: false,
          error_details: { consent_given: { required_checkbox: true } },
          actor_issuer:,
          target_issuer:,
        )
      end

      it 'does not send a consent notification email' do
        expect do
          post :create, params: { sts_consent_form: { consent_given: '' } }
        end.not_to change { ActionMailer::Base.deliveries.count }
      end
    end

    context 'when token exchange is disabled' do
      let(:token_exchange_enabled) { false }

      it 'redirects to the account page' do
        post :create, params: { sts_consent_form: { consent_given: 'consented' } }

        expect(response).to redirect_to(account_url)
      end
    end
  end

  describe '#cancel' do
    before { get :cancel }
    it 'redirects to the service provider and logs analytics' do
      expect(response).to redirect_to(sp.return_to_sp_url)
      expect(@analytics).to have_logged_event(
        :sts_consent_cancelled,
        redirect_url: sp.return_to_sp_url,
        actor_issuer:,
        target_issuer:,
      )
    end

    context 'when the authorization request names a registered redirect URI and state' do
      let(:sp) { create(:service_provider, redirect_uris: ['https://actor.example.gov/auth/result']) }
      let(:sp_request_url) do
        UriService.add_params(
          'http://www.example.com/openid_connect/authorize',
          client_id: sp.issuer,
          redirect_uri: 'https://actor.example.gov/auth/result',
          state: 'abc123',
        )
      end
      let(:access_denied_url) do
        'https://actor.example.gov/auth/result?error=access_denied&state=abc123'
      end

      it 'returns access_denied to the redirect URI and logs analytics' do
        expect(response).to redirect_to(access_denied_url)
        expect(@analytics).to have_logged_event(
          :sts_consent_cancelled,
          redirect_url: access_denied_url,
          actor_issuer:,
          target_issuer:,
        )
      end
    end

    context 'when there is no sp_session' do
      let(:sp_session) { {} }
      it 'redirects for a user without an SP request url' do
        expect(response).to redirect_to(account_url)
      end
    end

    context 'when token exchange is disabled' do
      let(:token_exchange_enabled) { false }

      it 'redirects to the account page' do
        expect(response).to redirect_to(account_url)
      end
    end
  end
end
