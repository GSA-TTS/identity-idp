require 'rails_helper'

RSpec.describe Idv::PhoneStepdownController do
  let(:user) { create(:user) }
  let(:stepdown_sp) { create(:service_provider, :idv) }
  let(:request_url) do
    'http://test.host/openid_connect/authorize?' + {
      client_id: stepdown_sp.issuer,
      redirect_uri: stepdown_sp.redirect_uris.first,
      response_type: 'code',
      scope: 'openid profile social_security_number',
      acr_values: Saml::Idp::Constants::IAL_VERIFIED_FACIAL_MATCH_REQUIRED_ACR,
      state: SecureRandom.hex,
      nonce: SecureRandom.hex,
    }.to_query
  end
  let(:allowed_issuers) { [stepdown_sp.issuer] }

  before do
    stub_analytics
    allow(controller).to receive(:sp_session).and_return(
      issuer: stepdown_sp.issuer,
      acr_values: Saml::Idp::Constants::IAL_VERIFIED_FACIAL_MATCH_REQUIRED_ACR,
      request_url:,
    )
    allow(IdentityConfig.store).to receive(:idv_resolution_stepdown_allowed_issuer)
      .and_return(allowed_issuers)

    if user
      stub_sign_in(user)
      subject.idv_session.welcome_visited = true
      subject.idv_session.idv_consent_given_at = Time.zone.now
      subject.idv_session.flow_path = 'standard'
      subject.idv_session.pii_from_doc = Pii::StateId.new(**Idp::Constants::MOCK_IDV_APPLICANT)
      subject.idv_session.ssn = Idp::Constants::MOCK_IDV_APPLICANT_WITH_SSN[:ssn]
      subject.idv_session.applicant = Idp::Constants::MOCK_IDV_APPLICANT_WITH_PHONE
      subject.idv_session.resolution_successful = true
      subject.idv_session.previous_phone_step_params = { phone: '7035555555' }
      subject.idv_session.vendor_phone_confirmation = false
      subject.idv_session.user_phone_confirmation = false
      subject.idv_session.stepdown_attempts = 1
    end
  end

  describe '#create' do
    it 'stores encrypted stepdown PII for the service provider' do
      post :create

      stepdown = controller.user_session[:idv_resolution_stepdown]
      decrypted_pii = JSON.parse(
        SessionEncryptor.new.kms_decrypt(stepdown[:encrypted_pii]),
        symbolize_names: true,
      )

      aggregate_failures do
        expect(stepdown).to include(issuer: stepdown_sp.issuer)
        expect(stepdown).not_to have_key(:pii)
        expect(decrypted_pii).to include(
          first_name: Idp::Constants::MOCK_IDV_APPLICANT[:first_name],
          ssn: Idp::Constants::MOCK_IDV_APPLICANT_WITH_SSN[:ssn],
        )
      end
    end

    it 'clears the in-progress IdV session' do
      post :create

      expect(controller.idv_session.pii_from_doc).to be_nil
    end

    it 'redirects back to the authorization request' do
      post :create

      expect(response).to redirect_to(request_url)
    end

    it 'logs an event' do
      post :create

      expect(@analytics).to have_logged_event(:idv_phone_stepdown_submitted, stepdown_attempts: 1)
    end

    shared_examples 'a request that cannot step down' do
      it 'redirects to the phone step without stepping down' do
        post :create

        aggregate_failures do
          expect(response).to redirect_to(idv_phone_url)
          expect(controller.user_session[:idv_resolution_stepdown]).to be_nil
          expect(@analytics).not_to have_logged_event(:idv_phone_stepdown_submitted)
        end
      end
    end

    context 'when the service provider is not allowed to step down' do
      let(:allowed_issuers) { [] }

      it_behaves_like 'a request that cannot step down'
    end

    context 'when the person has not failed a phone attempt' do
      before { subject.idv_session.stepdown_attempts = 0 }

      it_behaves_like 'a request that cannot step down'
    end

    context 'when the person has not submitted a phone number' do
      before { subject.idv_session.previous_phone_step_params = nil }

      it_behaves_like 'a request that cannot step down'
    end

    context 'when the phone was confirmed by the vendor' do
      before { subject.idv_session.vendor_phone_confirmation = true }

      it_behaves_like 'a request that cannot step down'
    end

    context 'when identity resolution has not passed' do
      before { subject.idv_session.resolution_successful = false }

      it 'does not step down' do
        post :create

        expect(controller.user_session[:idv_resolution_stepdown]).to be_nil
        expect(response).to be_redirect
      end
    end

    context 'when the user is not signed in' do
      let(:user) { nil }

      it 'redirects to sign in' do
        post :create

        expect(response).to redirect_to(new_user_session_url)
      end
    end
  end
end
