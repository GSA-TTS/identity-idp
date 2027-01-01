require 'rails_helper'

RSpec.describe Users::EmailConfirmationsController do
  describe '#create' do
    describe 'Valid email confirmation tokens' do
      it 'tracks a valid email confirmation token event' do
        stub_analytics

        user = create(:user)
        new_email = Faker::Internet.email

        expect(PushNotification::HttpPush).to receive(:deliver).once
          .with(PushNotification::RecoveryInformationChangedEvent.new(
            user: user,
          )).ordered

        add_email_form = AddUserEmailForm.new
        add_email_form.submit(user, email: new_email)
        email_record = add_email_form.email_address_record(new_email)

        get :create, params: { confirmation_token: email_record.reload.confirmation_token }

        expect(@analytics).to have_logged_event(
          'Add Email: Email Confirmation',
          success: true,
          from_select_email_flow: false,
          user_id: user.uuid,
        )
      end

      it 'rejects an otherwise valid token for unconfirmed users' do
        user = create(:user, :unconfirmed, email_addresses: [])
        new_email = Faker::Internet.email

        add_email_form = AddUserEmailForm.new
        add_email_form.submit(user, email: new_email)
        email_record = add_email_form.email_address_record(new_email)

        get :create, params: { confirmation_token: email_record.reload.confirmation_token }
        expect(user.email_addresses.confirmed.count).to eq 0
        expect(email_record.reload.confirmed_at).to eq nil
        expect(flash[:error]).to eq t('errors.messages.confirmation_invalid_token')
      end

      it 'rejects a token for an email address that no account has' do
        create(:email_address, :unconfirmed, user: nil, confirmation_token: 'token')

        get :create, params: { confirmation_token: 'token' }

        expect(flash[:error]).to eq t('errors.messages.confirmation_invalid_token')
      end

      it 'takes the first email address of an account that has a second factor' do
        user = create(:user, :with_webauthn_platform, email: nil)
        email_record = create(:email_address, :unconfirmed, user:, confirmation_token: 'token')

        get :create, params: { confirmation_token: 'token', request_id: 'request-id' }

        expect(email_record.reload).to be_confirmed
        expect(flash[:success]).to eq t('devise.confirmations.confirmed_but_sign_in')
        expect(response).to redirect_to(root_url(request_id: 'request-id'))
      end

      it 'rejects expired tokens' do
        user = create(:user)
        new_email = Faker::Internet.email

        add_email_form = AddUserEmailForm.new
        add_email_form.submit(user, email: new_email)
        email_record = add_email_form.email_address_record(new_email)

        travel(IdentityConfig.store.add_email_link_valid_for_hours.hours + 1.minute) do
          get :create, params: { confirmation_token: email_record.reload.confirmation_token }
        end

        expect(email_record.reload.confirmed_at).to eq nil
        expect(flash[:error]).to eq t('errors.messages.confirmation_invalid_token')
      end

      it 'rejects invalid tokens' do
        get :create, params: { confirmation_token: 'abc' }
        expect(flash[:error]).to eq t('errors.messages.confirmation_invalid_token')
      end
    end

    describe 'Invalid email confirmation tokens' do
      it 'rejects invalid parameters' do
        get :create, params: { confirmation_token: { confirmation_token: 'abc' } }
        expect(flash[:error]).to eq t('errors.messages.confirmation_invalid_token')
      end
    end

    describe '#process_successful_confirmation' do
      let(:user) { create(:user) }

      context 'adding an email from the account page' do
        before do
          stub_sign_in(user)
        end

        it 'redirects to the account page' do
          new_email = Faker::Internet.email

          add_email_form = AddUserEmailForm.new
          add_email_form.submit(user, email: new_email)
          email_record = add_email_form.email_address_record(new_email)

          get :create, params: { confirmation_token: email_record.reload.confirmation_token }

          expect(response).to redirect_to(account_url)
        end
      end

      context 'adding the first email address of an account' do
        let(:user) do
          create(:user, :with_webauthn_platform, email: nil, accepted_terms_at: Time.zone.now)
        end

        before do
          stub_sign_in(user)
          create(:email_address, :unconfirmed, user:, confirmation_token: 'token')
        end

        it 'redirects to the account page' do
          get :create, params: { confirmation_token: 'token' }

          expect(response).to redirect_to(account_url)
        end

        it 'goes on with the request from a service provider, with nothing to choose first' do
          request_url = openid_connect_authorize_url(client_id: 'example')
          controller.session[:sp] = { issuer: 'example', request_url: }

          get :create, params: { confirmation_token: 'token', request_id: 'request-id' }

          expect(response).to redirect_to(request_url)
        end
      end

      context 'adding an email from the service provider consent flow' do
        let(:confirmation_token) { 'token' }
        let(:sp_request_uuid) { 'request-id' }
        let(:request_id_param) {}

        before do
          stub_sign_in(user)
          ServiceProviderRequestProxy.create(
            issuer: 'http://localhost:3000',
            url: '',
            uuid: sp_request_uuid,
            ial: '1',
            acr_values: Saml::Idp::Constants::IAL1_AUTHN_CONTEXT_CLASSREF,
          )
        end

        it 'adds an email from the service provider consent flow' do
          stub_analytics
          new_email = Faker::Internet.email
          add_email_form = AddUserEmailForm.new
          add_email_form.submit(user, email: new_email, request_id: sp_request_uuid)
          email_record = add_email_form.email_address_record(new_email)

          get :create, params: {
            confirmation_token: email_record.reload.confirmation_token,
            request_id: sp_request_uuid,
            from_select_email_flow: 'true',
          }

          expect(@analytics).to have_logged_event(
            'Add Email: Email Confirmation',
            success: true,
            from_select_email_flow: true,
            user_id: user.uuid,
          )
          expect(response).to redirect_to(sign_up_select_email_url)
        end
      end
    end
  end
end
