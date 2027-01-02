require 'rails_helper'

RSpec.describe Idv::SessionErrorsController do
  shared_examples_for 'an idv session errors controller action' do
    context 'the user is authenticated and has not confirmed their profile' do
      let(:user) { build(:user) }

      it 'renders the error' do
        get action
        expect(response).to render_template(template)
      end

      it 'logs an event' do
        get action

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          hash_including(type: action.to_s),
        )
      end

      context 'fetch() request from form-steps-wait JS' do
        before do
          request.headers['X-Form-Steps-Wait'] = '1'
        end

        it 'returns an empty response' do
          get action
          expect(response).to have_http_status(204)
        end
        it 'does not log an event' do
          expect(@analytics).not_to have_logged_event('IdV: session error visited', anything)
          get action
        end
      end
    end

    context 'the user is authenticated and has confirmed their profile' do
      let(:verify_info_step_complete) { true }
      let(:user) { build(:user) }

      it 'redirects to the phone url' do
        get action

        expect(response).to redirect_to(idv_phone_url)
      end
      it 'does not log an event' do
        get action

        expect(@analytics).not_to have_logged_event(
          'IdV: session error visited',
          hash_including(type: action.to_s),
        )
      end
    end
  end

  shared_examples_for 'non-authenticated idv session errors controller action' do
    context 'the user is not authenticated and in doc capture flow' do
      before do
        user = create(:user, :fully_registered)
        controller.session[:doc_capture_user_id] = user.id
      end
      it 'renders the error' do
        get action
        expect(response).to render_template(template)
      end
      it 'logs an event' do
        get action

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          hash_including(type: action.to_s),
        )
      end

      context 'fetch() request from form-steps-wait JS' do
        before do
          request.headers['X-Form-Steps-Wait'] = '1'
        end

        it 'returns an empty response' do
          get action
          expect(response).to have_http_status(204)
        end
        it 'does not log an event' do
          get action

          expect(@analytics).not_to have_logged_event('IdV: session error visited', anything)
        end
      end
    end

    context 'the user is not authenticated and not recovering their account' do
      it 'redirects to sign in' do
        get action

        expect(response).to redirect_to(new_user_session_url)
      end
      it 'does not log an event' do
        get action

        expect(@analytics).not_to have_logged_event(
          'IdV: session error visited',
          hash_including(type: action.to_s),
        )
      end
    end

    context 'the user is in the hybrid flow' do
      render_views
      let(:hybrid_user) { create(:user) }

      before do
        session[:doc_capture_user_id] = hybrid_user.id
        allow(subject).to receive(:hybrid_user).and_return(hybrid_user)
      end

      it 'renders the error template' do
        get action
        expect(response).to render_template(template)
      end
    end
  end

  shared_examples_for 'an idv session errors action that assigns passport' do
    let(:user) { create(:user, :fully_registered) }

    it 'is false when the user did not choose a passport' do
      get action

      expect(assigns(:passport)).to eq(false)
    end

    context 'when the user requested a passport book for online document capture' do
      before do
        document_capture_session = create(:document_capture_session, :passport_requested, user:)
        controller.idv_session.document_capture_session_uuid = document_capture_session.uuid
      end

      it 'is true' do
        get action

        expect(assigns(:passport)).to eq(true)
      end
    end

    context 'when the user requested a state ID for online document capture' do
      before do
        document_capture_session = create(
          :document_capture_session,
          user:,
          document_type_requested: Idp::Constants::DocumentTypes::STATE_ID_CARD,
        )
        controller.idv_session.document_capture_session_uuid = document_capture_session.uuid
      end

      it 'is false' do
        get action

        expect(assigns(:passport)).to eq(false)
      end
    end

    context 'when the establishing in-person enrollment is for a passport book' do
      before do
        create(:in_person_enrollment, :establishing, user:, document_type: :passport_book)
      end

      it 'is true' do
        get action

        expect(assigns(:passport)).to eq(true)
      end
    end
  end

  # The refreshed layout shows these errors as an alert on Verify your information instead of on
  # a page of their own. The in-person flow has its own Verify your information page and keeps
  # the error page.
  shared_examples_for 'an idv session error shown on verify info in the NDS layout' do |warning|
    let(:user) { create(:user) }
    let(:flow_params) { {} }

    subject(:response) { get action, params: flow_params }

    before { allow(controller).to receive(:nds_layout?).and_return(true) }

    it 'redirects to verify info with the warning in the flash' do
      expect(response).to redirect_to(idv_verify_info_url)
      expect(flash[:resolution_warning]).to eq(warning)
    end

    it 'logs an event' do
      response

      expect(@analytics).to have_logged_event(
        'IdV: session error visited',
        hash_including(type: action.to_s),
      )
    end

    context 'in the in-person proofing flow' do
      let(:flow_params) { { flow: 'in_person' } }

      it 'renders the error' do
        expect(response).to render_template(template)
        expect(flash[:resolution_warning]).to be_nil
      end
    end
  end

  let(:verify_info_step_complete) { false }
  let(:user) { nil }

  before do
    if user
      stub_sign_in(user)
      controller.idv_session.resolution_successful = verify_info_step_complete
      controller.idv_session.address_verification_mechanism = nil
      controller.idv_session.ssn = nil
    end

    stub_analytics
  end

  describe 'before_actions' do
    it 'includes before_actions from IdvSessionConcern' do
      expect(subject).to have_actions(:before, :redirect_unless_sp_requested_verification)
    end
  end

  describe '#exception' do
    let(:action) { :exception }
    let(:template) { 'idv/session_errors/exception' }
    let(:params) { {} }

    subject(:response) { get action, params: params }

    it_behaves_like 'an idv session errors controller action'
    it_behaves_like 'non-authenticated idv session errors controller action'
    it_behaves_like 'an idv session error shown on verify info in the NDS layout', 'exception'

    context 'with the NDS layout' do
      let(:user) { create(:user) }

      before { allow(controller).to receive(:nds_layout?).and_return(true) }

      it 'does not pass a count of remaining attempts' do
        response

        expect(flash[:resolution_warning_attempts]).to be_nil
      end
    end
  end

  describe '#warning' do
    let(:action) { :warning }
    let(:template) { 'idv/session_errors/warning' }
    let(:params) { {} }

    subject(:response) { get :warning, params: params }

    it_behaves_like 'an idv session errors controller action'
    it_behaves_like 'non-authenticated idv session errors controller action'
    it_behaves_like 'an idv session errors action that assigns passport'
    it_behaves_like 'an idv session error shown on verify info in the NDS layout', 'sessions'

    context 'with the NDS layout' do
      let(:user) { create(:user) }

      before do
        allow(controller).to receive(:nds_layout?).and_return(true)
        RateLimiter.new(rate_limit_type: :idv_resolution, user: user).increment!
      end

      it 'passes the count of remaining attempts' do
        response

        expect(flash[:resolution_warning_attempts]).to eq(IdentityConfig.store.idv_max_attempts - 1)
        expect(flash[:resolution_warning_stepdown]).to be_nil
      end

      context 'with a driver\'s license after a failure counted toward stepping down' do
        before { controller.idv_session.stepdown_attempts = 1 }

        it 'passes the stepdown retry and 1 remaining attempt to verify info' do
          expect(response).to redirect_to(idv_verify_info_url)
          expect(flash[:resolution_warning]).to eq('sessions')
          expect(flash[:resolution_warning_stepdown]).to eq(true)
          expect(flash[:resolution_warning_attempts]).to eq(1)
        end
      end

      context 'when the user requested a passport book for online document capture' do
        before do
          document_capture_session = create(:document_capture_session, :passport_requested, user:)
          controller.idv_session.document_capture_session_uuid = document_capture_session.uuid
        end

        it 'renders the error, which has passport copy' do
          expect(response).to render_template(template)
          expect(flash[:resolution_warning]).to be_nil
        end
      end
    end

    context 'with rate limit attempts' do
      let(:user) { create(:user) }

      before do
        RateLimiter.new(rate_limit_type: :idv_resolution, user: user).increment!
      end

      it 'assigns remaining count' do
        response

        expect(assigns(:remaining_submit_attempts)).to be_kind_of(Numeric)
      end

      it 'assigns URL to try again' do
        response

        expect(assigns(:try_again_path)).to eq(idv_verify_info_url)
      end

      it 'logs an event with attempts remaining' do
        response

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          type: action.to_s,
          remaining_submit_attempts: IdentityConfig.store.idv_max_attempts - 1,
        )
      end

      it 'is not a stepdown retry' do
        response

        expect(assigns(:stepdown_retry)).to eq(false)
      end

      context 'after a failure counted toward stepping down' do
        before { controller.idv_session.stepdown_attempts = 1 }

        it 'is a stepdown retry with 1 attempt remaining' do
          response

          expect(assigns(:stepdown_retry)).to eq(true)
          expect(assigns(:remaining_submit_attempts)).to eq(1)
        end

        it 'is not a stepdown retry when the next failure reaches the limit' do
          limiter = RateLimiter.new(rate_limit_type: :idv_resolution, user: user)
          limiter.increment! until limiter.remaining_count == 1

          response

          expect(assigns(:stepdown_retry)).to eq(false)
          expect(assigns(:remaining_submit_attempts)).to eq(1)
        end

        it 'still logs the rate limit count' do
          response

          expect(@analytics).to have_logged_event(
            'IdV: session error visited',
            type: action.to_s,
            remaining_submit_attempts: IdentityConfig.store.idv_max_attempts - 1,
          )
        end
      end

      context 'in in-person proofing flow' do
        let(:params) { { flow: 'in_person' } }

        it 'assigns URL to try again' do
          response

          expect(assigns(:try_again_path)).to eq(idv_in_person_verify_info_url)
        end
      end
    end
  end

  describe '#state_id_warning' do
    let(:action) { :state_id_warning }
    let(:template) { 'idv/session_errors/state_id_warning' }
    let(:params) { {} }

    subject(:response) { get action, params: params }

    it_behaves_like 'an idv session errors controller action'
    it_behaves_like 'non-authenticated idv session errors controller action'

    describe 'try again URL' do
      let(:user) { create(:user) }

      it 'assigns URL to try again' do
        response
        expect(assigns(:try_again_path)).to eq(idv_verify_info_url)
      end

      context 'in in-person proofing flow' do
        let(:params) { { flow: 'in_person' } }

        it 'assigns URL to try again' do
          response
          expect(assigns(:try_again_path)).to eq(idv_in_person_verify_info_url)
        end
      end
    end
  end

  describe '#address_warning' do
    let(:action) { :address_warning }
    let(:template) { 'idv/session_errors/address_warning' }

    subject(:response) { get action }
    it_behaves_like 'an idv session errors controller action'
    it_behaves_like 'an idv session error shown on verify info in the NDS layout', 'address'

    context 'with the NDS layout' do
      let(:user) { create(:user) }

      before do
        allow(controller).to receive(:nds_layout?).and_return(true)
        RateLimiter.new(rate_limit_type: :idv_resolution, user: user).increment!
      end

      it 'passes the count of remaining attempts' do
        response

        expect(flash[:resolution_warning_attempts]).to eq(IdentityConfig.store.idv_max_attempts - 1)
      end
    end

    context 'with rate limit attempts' do
      let(:user) { create(:user) }

      before do
        RateLimiter.new(rate_limit_type: :idv_resolution, user: user).increment!
      end

      it 'assigns remaining count' do
        response

        expect(assigns(:remaining_submit_attempts)).to be_kind_of(Numeric)
      end

      it 'assigns URL to try again' do
        response

        expect(assigns(:address_path)).to eq(idv_address_url)
      end

      it 'logs an event with attempts remaining' do
        response

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          type: action.to_s,
          remaining_submit_attempts: IdentityConfig.store.idv_max_attempts - 1,
        )
      end
    end

    context 'while rate limited' do
      let(:user) { create(:user) }

      before do
        RateLimiter.new(rate_limit_type: :idv_resolution, user: user).increment_to_limited!
      end

      it 'assigns expiration time' do
        get action

        expect(assigns(:expires_at)).not_to eq(Time.zone.now)
      end

      it 'logs an event with attempts remaining' do
        get action

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          type: 'address_warning',
          remaining_submit_attempts: 0,
        )
      end
    end
  end

  describe '#failure' do
    let(:action) { :failure }
    let(:template) { 'idv/session_errors/failure' }

    it_behaves_like 'an idv session errors controller action'
    it_behaves_like 'non-authenticated idv session errors controller action'
    it_behaves_like 'an idv session errors action that assigns passport'

    context 'while rate limited' do
      let(:user) { create(:user) }

      before do
        RateLimiter.new(rate_limit_type: :idv_resolution, user: user).increment_to_limited!
      end

      it 'assigns expiration time' do
        get action

        expect(assigns(:expires_at)).to be_kind_of(Time)
      end

      it 'assigns sp_name' do
        decorated_sp_session = double
        allow(decorated_sp_session).to receive(:sp_name).and_return('Example SP')
        allow(controller).to receive(:decorated_sp_session).and_return(decorated_sp_session)
        get action
        expect(assigns(:sp_name)).to eql('Example SP')
      end

      it 'logs an event with attempts remaining' do
        get action

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          type: action.to_s,
          remaining_submit_attempts: 0,
        )
      end
    end
  end

  describe '#ssn_failure' do
    let(:action) { :ssn_failure }
    let(:template) { 'idv/session_errors/failure' }

    it_behaves_like 'an idv session errors controller action'

    context 'when the user requested a passport book' do
      let(:user) { create(:user, :fully_registered) }

      before do
        document_capture_session = create(:document_capture_session, :passport_requested, user:)
        controller.idv_session.document_capture_session_uuid = document_capture_session.uuid
      end

      it 'does not assign passport, so the page keeps the generic copy' do
        get action

        expect(assigns(:passport)).to be_nil
      end
    end

    context 'while rate limited' do
      let(:user) { build(:user) }
      let(:ssn) { '666666666' }

      around do |ex|
        freeze_time { ex.run }
      end

      before do
        RateLimiter.new(
          rate_limit_type: :proof_ssn,
          target: Pii::Fingerprinter.fingerprint(ssn),
        ).increment_to_limited!
        controller.idv_session.ssn = ssn
      end

      it 'assigns expiration time' do
        get action

        expect(assigns(:expires_at)).not_to eq(Time.zone.now)
      end

      it 'logs an event with attempts remaining' do
        get action

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          type: 'ssn_failure',
          remaining_submit_attempts: 0,
        )
      end
    end
  end

  describe '#rate_limited' do
    let(:action) { :rate_limited }
    let(:template) { 'idv/session_errors/rate_limited' }

    it_behaves_like 'an idv session errors controller action'
    it_behaves_like 'non-authenticated idv session errors controller action'

    context 'while rate limited' do
      let(:user) { create(:user) }

      before do
        RateLimiter.new(rate_limit_type: :idv_doc_auth, user: user).increment_to_limited!
      end

      it 'assigns expiration time' do
        get action

        expect(assigns(:expires_at)).to be_kind_of(Time)
      end

      it 'logs an event with attempts remaining' do
        get action

        expect(@analytics).to have_logged_event(
          'IdV: session error visited',
          type: action.to_s,
          remaining_submit_attempts: 0,
        )
      end
    end
  end
end
