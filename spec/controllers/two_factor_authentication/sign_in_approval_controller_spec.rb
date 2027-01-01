require 'rails_helper'

RSpec.describe TwoFactorAuthentication::SignInApprovalController do
  let(:user) { create(:user, :with_phone, sign_in_approval_enabled_at: Time.zone.now) }
  let(:approval_request) { user.sign_in_approval_requests.last }

  before do
    allow(IdentityConfig.store).to receive(:sign_in_approval_enabled).and_return(true)
    create(:webauthn_configuration, :platform_authenticator, user:)
    stub_analytics
    stub_attempts_tracker
    allow(@attempts_api_tracker).to receive(:mfa_login_auth_submitted)
    sign_in_before_2fa(user)
  end

  shared_examples 'an action for people who can approve on their phone' do
    it 'redirects when the person has not turned it on' do
      controller.current_user.update!(sign_in_approval_enabled_at: nil)

      expect(action).to redirect_to(login_two_factor_options_url)
      expect(user.sign_in_approval_requests).to be_empty
    end

    it 'redirects when confirming a change to the account' do
      controller.user_session[:context] = 'reauthentication'

      expect(action).to redirect_to(login_two_factor_options_url)
      expect(user.sign_in_approval_requests).to be_empty
    end

    %i[phishing_resistant_required? piv_cac_required?].each do |requirement|
      it "redirects when the agency needs more (#{requirement})" do
        allow_any_instance_of(ServiceProviderMfaPolicy).to receive(requirement).and_return(true)

        expect(action).to redirect_to(login_two_factor_options_url)
        expect(user.sign_in_approval_requests).to be_empty
      end
    end
  end

  describe '#show' do
    subject(:action) { get :show }

    it_behaves_like 'an action for people who can approve on their phone'

    it 'starts a request and shows its number' do
      device = create(:device, user:, cookie_uuid: 'computer')
      cookies[:device] = 'computer'
      sp = build(:service_provider, issuer: 'urn:sp')
      allow(controller).to receive(:current_sp).and_return(sp)

      action

      expect(approval_request).to be_pending
      expect(approval_request).to have_attributes(device:, issuer: 'urn:sp')
      expect(approval_request.approve!(number: assigns(:number))).to eq(:approved)
      expect(@analytics).to have_logged_event(:sign_in_approval_requested)
    end

    it 'alerts the phone once, without saying what the sign-in is for' do
      allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(true)
      AppPush::TestAdapter.deliveries.clear
      create(:app_push_device, user:, previews: true)
      2.times { get :show }

      expect(AppPush::TestAdapter.deliveries.sole.message).to have_attributes(
        kind: 'sign_in_approval',
        id: approval_request.uuid,
        body: t('app_push.sign_in_approval'),
        expires_at: be_within(5.seconds).of(approval_request.expires_at),
      )
    end

    it 'shows the same number while the request waits' do
      get :show
      number = assigns(:number)

      expect { get :show }.to_not change { user.sign_in_approval_requests.count }
      expect(assigns(:number)).to eq(number)
    end

    it 'stops after five requests in an hour' do
      freeze_time
      5.times do
        get :show
        SignInApprovalRequest.last.cancel!
      end

      expect { get :show }.to_not change { user.sign_in_approval_requests.count }
      expect(response).to redirect_to(login_two_factor_options_url)
      expect(flash[:error]).to eq(
        t('two_factor_authentication.sign_in_approval.rate_limited', timeout: '1 hour'),
      )
      expect(@analytics).to have_logged_event(
        'Rate Limit Reached',
        limiter_type: :sign_in_approval_request,
      )
    end
  end

  describe '#create' do
    subject(:action) { post :create }

    it_behaves_like 'an action for people who can approve on their phone'

    it 'signs in once when the request was approved' do
      get :show
      approval_request.approve!(number: assigns(:number))

      expect(post(:create)).to redirect_to(account_path)
      expect(approval_request.reload.status).to eq('completed')
      expect(controller.user_session[:auth_events]).to match(
        [hash_including(auth_method: 'sign_in_approval')],
      )
      expect(RateLimiter.new(user:, rate_limit_type: :sign_in_approval_request).attempts).to eq(0)
      expect(@analytics).to have_logged_event(
        'Multi-Factor Authentication',
        hash_including(success: true, multi_factor_auth_method: 'sign_in_approval'),
      )
      expect(@attempts_api_tracker).to have_received(:mfa_login_auth_submitted).with(
        mfa_device_type: 'sign_in_approval',
        success: true,
        failure_reason: nil,
        reauthentication: false,
      )
    end

    it 'goes back to the number while the request waits' do
      get :show

      expect(action).to redirect_to(login_two_factor_approval_url)
      expect(flash[:info]).to eq(t('two_factor_authentication.sign_in_approval.still_waiting'))
      expect(controller.user_session[:auth_events]).to be_nil
    end

    it 'goes to the number when this session has no request' do
      approved = create(:sign_in_approval_request, :approved, user:)

      expect(action).to redirect_to(login_two_factor_approval_url)
      expect(approved.reload.status).to eq('approved')
      expect(controller.user_session[:auth_events]).to be_nil
    end

    %w[denied failed].each do |status|
      it "does not sign in when the request was #{status}" do
        get :show
        approval_request.update!(status:)

        expect(action).to redirect_to(login_two_factor_options_url)
        expect(flash[:error]).to eq(t("two_factor_authentication.sign_in_approval.#{status}"))
        expect(controller.user_session[:auth_events]).to be_nil
        expect(user.events.last.event_type).to eq('sign_in_unsuccessful_2fa')
        expect(@attempts_api_tracker).to have_received(:mfa_login_auth_submitted).with(
          mfa_device_type: 'sign_in_approval',
          success: false,
          failure_reason: { sign_in_approval: [status] },
          reauthentication: false,
        )
      end
    end

    it 'does not sign in, or count a failure, when a newer request replaced this one' do
      get :show
      SignInApprovalRequest.start!(user:)

      expect(action).to redirect_to(login_two_factor_options_url)
      expect(flash[:error]).to eq(t('two_factor_authentication.sign_in_approval.expired'))
      expect(@attempts_api_tracker).to_not have_received(:mfa_login_auth_submitted)
    end

    it 'does not sign in with an approval that expired' do
      get :show
      approval_request.approve!(number: assigns(:number))

      travel_to(11.minutes.from_now) do
        expect(action).to redirect_to(login_two_factor_options_url)
        expect(flash[:error]).to eq(t('two_factor_authentication.sign_in_approval.expired'))
        expect(approval_request.reload.status).to eq('approved')
      end
    end
  end

  describe '#destroy' do
    subject(:action) { delete :destroy }

    it_behaves_like 'an action for people who can approve on their phone'

    it 'ends the request, so the phone stops showing it' do
      get :show

      expect(action).to redirect_to(login_two_factor_options_url)
      expect(approval_request.reload.status).to eq('cancelled')
      expect(flash[:error]).to be_nil
    end
  end

  describe '#status' do
    subject(:action) { get :status }

    it_behaves_like 'an action for people who can approve on their phone'

    it 'says whether to keep waiting, and nothing else' do
      get :show
      number = assigns(:number)

      get :status
      expect(response).to have_http_status(:accepted)
      expect(response.body).to be_empty

      approval_request.approve!(number:)
      get :status
      expect(response).to have_http_status(:ok)
      expect(response.body).to be_empty
    end
  end
end
