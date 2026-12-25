require 'rails_helper'

RSpec.describe Idv::Incode::DocumentCaptureController do
  include FlowPolicyHelper

  let(:idv_vendor) { Idp::Constants::Vendors::INCODE }
  let(:vendor_switching_enabled) { true }
  let(:incode_enabled) { true }
  let(:incode_api_key) { 'test-api-key' }
  let(:incode_api_url) { 'https://fake-incode-api.test/0' }
  let(:incode_sdk_url) { 'https://fake-incode-sdk.test/sdk/onBoarding.js' }
  let(:incode_flow_id) { 'test-flow-id' }
  let(:incode_session_token) { 'incode-jwt-session-token' }
  let(:user) { create(:user) }
  let(:doc_auth_success) { true }
  let(:facial_match_required) { false }
  let(:flow_path) { 'standard' }
  let(:document_type_requested) { Idp::Constants::DocumentTypes::STATE_ID_CARD }
  let(:document_type_received) { document_type_requested }
  let(:issuer) { 'standard-issuer' }

  let(:document_capture_session) do
    create(
      :document_capture_session,
      user:,
      requested_at: Time.zone.now,
      doc_auth_vendor: idv_vendor,
      document_type_requested:,
      issuer:,
    )
  end
  let(:document_capture_session_uuid) { document_capture_session&.uuid }

  before do
    stub_sign_in(user)
    stub_up_to(:hybrid_handoff, idv_session: subject.idv_session)
    subject.idv_session.flow_path = flow_path
    subject.idv_session.skip_hybrid_handoff = true
    subject.idv_session.document_capture_session_uuid = document_capture_session_uuid

    acr_values = facial_match_required ?
      Saml::Idp::Constants::IAL_VERIFIED_FACIAL_MATCH_REQUIRED_ACR :
      Saml::Idp::Constants::IAL_VERIFIED_ACR
    resolved_authn_context = Component::Parser.new(acr_values:).parse
    allow(controller).to receive(:resolved_authn_context_result)
      .and_return(resolved_authn_context)

    allow(IdentityConfig.store).to receive_messages(
      incode_enabled:,
      incode_api_key:,
      incode_api_url:,
      incode_sdk_url:,
      incode_flow_id:,
      doc_auth_vendor: idv_vendor,
      doc_auth_vendor_default: idv_vendor,
      doc_auth_vendor_switching_enabled: vendor_switching_enabled,
      doc_auth_selfie_vendor_default: idv_vendor,
      doc_auth_selfie_vendor_switching_enabled: vendor_switching_enabled,
    )

    stub_request(:post, "#{incode_api_url}/omni/start").to_return(
      status: 200,
      headers: { 'Content-Type' => 'application/json' },
      body: { token: incode_session_token, interviewId: 'interview-123' }.to_json,
    )

    user_session = {}
    allow(subject).to receive(:user_session).and_return(user_session)

    stub_analytics
  end

  describe '#step_info' do
    it 'returns a valid StepInfo object' do
      expect(described_class.step_info).to be_valid
    end

    describe '#undo_step' do
      let(:idv_session) do
        Idv::Session.new(
          user_session: {},
          current_user: user,
          service_provider: nil,
        ).tap do |session|
          session.pii_from_doc = { name: 'Test' }
          session.had_barcode_attention_error = true
          session.had_barcode_read_failure = false
          session.selfie_check_performed = true
          session.source_check_vendor = 'aamva'
          session.aamva_verified_attributes = [:first_name]
        end
      end

      it 'resets relevant fields on idv_session to nil' do
        described_class.step_info.undo_step.call(idv_session:, user:)
        aggregate_failures do
          expect(idv_session.pii_from_doc).to be_nil
          expect(idv_session.had_barcode_attention_error).to be_nil
          expect(idv_session.had_barcode_read_failure).to be_nil
          expect(idv_session.selfie_check_performed).to be_nil
          expect(idv_session.source_check_vendor).to be_nil
          expect(idv_session.aamva_verified_attributes).to be_nil
        end
      end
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

    context 'when user has not completed choose_id_type' do
      let(:document_type_requested) { nil }

      it 'redirects to choose_id_type' do
        get :show

        expect(response).to redirect_to(idv_choose_id_type_url)
      end
    end

    context 'when doc_auth_vendor is not Incode' do
      context 'when doc_auth_vendor is LexisNexis' do
        let(:idv_vendor) { Idp::Constants::Vendors::LEXIS_NEXIS }

        it 'redirects to the LN/mock controller' do
          get :show

          expect(response).to redirect_to(idv_document_capture_url)
        end
      end

      context 'when doc_auth_vendor is Socure' do
        let(:idv_vendor) { Idp::Constants::Vendors::SOCURE }

        it 'redirects to the Socure controller' do
          get :show

          expect(response).to redirect_to(idv_socure_document_capture_url)
        end
      end
    end

    it 'creates a server-side Incode session, passes only the session token, and logs visited' do
      expect(subject).to receive(:render).with(
        :show,
        locals: {
          id_type: Idp::Constants::DocumentTypes::STATE_ID_CARD,
          incode_api_url: incode_api_url,
          incode_sdk_url: incode_sdk_url,
          incode_flow_id: incode_flow_id,
          incode_interview_id: 'interview-123',
          incode_session_token: incode_session_token,
          update_url: idv_incode_document_capture_update_url,
        },
      ).and_call_original

      get :show

      expect(response).to render_template(:show)
      csp_directives = response.request.content_security_policy.directives
      expect(csp_directives['connect-src']).to include(described_class::INCODE_WASM_CDN_URL)
      expect(csp_directives['connect-src']).not_to include('https://*.cloudfront.net')
      expect(csp_directives['script-src']).to include(described_class::INCODE_WASM_CDN_URL)
      expect(csp_directives['script-src']).not_to include('https://*.cloudfront.net')
      expect(csp_directives['img-src']).to include(described_class::INCODE_WASM_CDN_URL)
      expect(csp_directives['img-src']).not_to include('https://*.cloudfront.net')
      expect(@analytics).to have_logged_event(
        'IdV: doc auth document_capture visited',
        hash_including(
          step: 'incode_document_capture',
          flow_path: 'standard',
          analytics_id: 'Doc Auth',
        ),
      )
    end

    context 'when passport is requested' do
      let(:document_type_requested) { Idp::Constants::DocumentTypes::PASSPORT }

      before do
        allow(IdentityConfig.store).to receive_messages(
          doc_auth_passport_vendor_default: idv_vendor,
          doc_auth_passport_vendor_switching_enabled: vendor_switching_enabled,
        )
      end

      it 'renders the show template with passport id_type and session token' do
        expect(subject).to receive(:render).with(
          :show,
          locals: hash_including(
            id_type: Idp::Constants::DocumentTypes::PASSPORT,
            incode_session_token: incode_session_token,
          ),
        ).and_call_original

        get :show

        expect(response).to render_template(:show)
      end
    end

    context 'when the server-side Incode session request fails' do
      before do
        stub_request(:post, "#{incode_api_url}/omni/start").to_return(status: 500, body: '')
      end

      it 'flashes a network error and redirects back to choose_id_type' do
        get :show

        expect(flash[:error]).to eq(I18n.t('doc_auth.errors.general.network_error'))
        expect(response).to redirect_to(idv_choose_id_type_url)
      end
    end
  end

  describe '#update' do
    let(:pii_from_doc) do
      # The real Incode response builds Date objects for these fields, so mirror
      # that here (DocPiiForm passes the values through to AAMVA unchanged).
      Pii::StateId.new(
        **Idp::Constants::MOCK_IDV_APPLICANT.slice(*Pii::StateId.members).merge(
          dob: Date.new(1938, 10, 6),
          state_id_issued: Date.new(2019, 12, 31),
          state_id_expiration: Date.new(2099, 12, 31),
        ),
      )
    end
    let(:client_response) do
      DocAuth::Response.new(
        success: true,
        pii_from_doc: pii_from_doc,
        extra: { vendor: 'Incode', document_type_received: pii_from_doc.document_type_received },
      )
    end
    let(:incode_client) { instance_double(DocAuth::Incode::DocumentCaptureClient) }
    let(:aamva_verifier) { instance_double(DocAuth::Aamva::Verifier) }
    let(:aamva_success) { true }
    let(:aamva_result) do
      DocAuth::StateIdResult.new(
        success: aamva_success,
        errors: aamva_success ? {} : { state_id_number: ['error'] },
        vendor_name: 'aamva:state_id',
        verified_attributes: [:first_name, :last_name, :dob],
      )
    end

    before do
      subject.idv_session.incode_interview_id = 'interview-123'
      subject.idv_session.incode_session_token = incode_session_token
      allow(DocAuth::Incode::DocumentCaptureClient).to receive(:new).and_return(incode_client)
      allow(incode_client).to receive(:fetch).and_return(client_response)
      allow(DocAuth::Aamva::Verifier).to receive(:new).and_return(aamva_verifier)
      allow(aamva_verifier).to receive(:call).and_return(aamva_result)
    end

    context 'when the document passes doc auth and AAMVA' do
      it 'runs the state ID through AAMVA, stores the result, and redirects to ssn' do
        get :update

        expect(incode_client).to have_received(:fetch)
        expect(aamva_verifier).to have_received(:call).with(
          hash_including(
            ipp_enrollment_in_progress: false,
            applicant_pii: hash_including(
              dob: '1938-10-06',
              state_id_issued: '2019-12-31',
              state_id_expiration: '2099-12-31',
            ),
          ),
        )
        expect(document_capture_session.reload.load_result.aamva_status).to eq(:passed)
        expect(response).to redirect_to(idv_ssn_url)
        expect(subject.idv_session.pii_from_doc).to be_present
        expect(@analytics).to have_logged_event(
          'IdV: doc auth document_capture submitted',
          hash_including(
            success: true,
            step: 'incode_document_capture',
            flow_path: 'standard',
          ),
        )
      end

      context 'when passport is requested and stored result passes' do
        let(:document_type_requested) { Idp::Constants::DocumentTypes::PASSPORT }
        let(:stored_result) do
          DocumentCaptureSessionResult.new(
            id: SecureRandom.uuid,
            success: true,
            doc_auth_success: true,
            selfie_status: :none,
            pii: {
              first_name: 'Testy',
              last_name: 'Testerson',
              document_type_received: Idp::Constants::DocumentTypes::PASSPORT,
            },
            attention_with_barcode: false,
            mrz_status: :pass,
          )
        end

        it 'extracts pii and redirects to ssn' do
          get :update

          expect(response).to redirect_to(idv_ssn_url)
          expect(subject.idv_session.pii_from_doc.document_type_received).to eq(
            Idp::Constants::DocumentTypes::PASSPORT,
          )
        end
      end
    end

    it 'clears the Incode interview id and session token from the idv_session' do
      get :update

      expect(subject.idv_session.incode_interview_id).to be_nil
      expect(subject.idv_session.incode_session_token).to be_nil
    end

    context 'when a passport was requested' do
      let(:document_type_requested) { Idp::Constants::DocumentTypes::PASSPORT }

      it 'does not run the state ID OCR + AAMVA pipeline' do
        get :update

        expect(incode_client).not_to have_received(:fetch)
        expect(aamva_verifier).not_to have_received(:call)
        expect(response).to redirect_to(idv_incode_document_capture_url)
      end
    end

    context 'when AAMVA verification fails' do
      let(:aamva_success) { false }

      it 'stores an aamva failure and redirects back to incode document_capture' do
        get :update

        expect(document_capture_session.reload.load_result.aamva_status).to eq(:failed)
        expect(response).to redirect_to(idv_incode_document_capture_url)
        expect(@analytics).to have_logged_event(
          'IdV: doc auth document_capture submitted',
          hash_including(
            success: false,
            step: 'incode_document_capture',
            flow_path: 'standard',
          ),
        )
      end
    end

    context 'when the Incode result cannot be retrieved' do
      let(:client_response) do
        DocAuth::Response.new(success: false, errors: { network: true })
      end

      it 'does not call AAMVA and redirects back to incode document_capture' do
        get :update

        expect(aamva_verifier).not_to have_received(:call)
        expect(response).to redirect_to(idv_incode_document_capture_url)
      end
    end
  end
end
