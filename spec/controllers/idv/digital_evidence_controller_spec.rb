require 'rails_helper'

RSpec.describe Idv::DigitalEvidenceController do
  let(:user) { create(:user, :fully_registered) }
  let(:enabled) { true }
  let(:evidence) { Idv::DigitalEvidence::MDL_WALLET }
  let(:document_capture_session) do
    DocumentCaptureSession.create!(user:, requested_at: Time.zone.now)
  end
  let(:pii) do
    Pii::StateId.new(
      **Idp::Constants::MOCK_IDV_APPLICANT,
      document_type_received: Idp::Constants::DocumentTypes::MDL,
    )
  end
  let(:digital_id) { { format: 'openid4vp_dc_api', doc_type: 'org.iso.18013.5.1.mDL' } }
  let(:uuid) { document_capture_session.uuid }

  before do
    stub_sign_in(user)
    stub_analytics
    allow(IdentityConfig.store).to receive(:idv_digital_evidence_enabled).and_return(enabled)
    subject.idv_session.welcome_visited = true
    subject.idv_session.idv_consent_given_at = Time.zone.now
    subject.idv_session.flow_path = 'hybrid'
    subject.idv_session.document_capture_session_uuid = document_capture_session.uuid
    document_capture_session.request_wallet_id!
    document_capture_session.store_result_from_response(
      DocAuth::Response.new(success: true, pii_from_doc: pii, extra: { vendor: 'DigitalId' }),
      attempt: 1,
      digital_id:,
      digital_evidence: evidence,
    )
  end

  def post_ssn(ssn = '900-66-1234')
    post :ssn, params: { document_capture_session_uuid: uuid, ssn: }, as: :json
  end

  describe '#ssn' do
    it 'completes the document step from the evidence and stores the SSN' do
      post_ssn

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to include(
        'step' => 'verify_info', 'resolution' => 'ready', 'evidence' => 'mdl_wallet',
      )
      expect(subject.idv_session.pii_from_doc.first_name).to eq('FAKEY')
      expect(subject.idv_session.ssn).to eq('900661234')
      expect(subject.idv_session.digital_evidence_type).to eq('mdl_wallet')
      expect(subject.idv_session.selfie_check_performed).to eq(false)
      expect(@analytics).to have_logged_event(
        :idv_digital_evidence_accepted,
        evidence: 'mdl_wallet',
      )
      expect(@analytics).to have_logged_event(
        'IdV: doc auth ssn submitted', hash_including(success: true, step: 'ssn')
      )
    end

    context 'with the flag off' do
      let(:enabled) { false }

      it 'is unavailable and changes nothing' do
        post_ssn

        expect(response).to have_http_status(:service_unavailable)
        expect(JSON.parse(response.body)).to eq('error' => 'unavailable')
        expect(subject.idv_session.pii_from_doc).to be_nil
        expect(subject.idv_session.ssn).to be_nil
      end
    end

    context 'with a result from document photos' do
      let(:evidence) { nil }

      it 'does not take it as digital evidence' do
        post_ssn

        expect(response).to have_http_status(:conflict)
        expect(JSON.parse(response.body)).to include('error' => 'evidence_missing')
        expect(subject.idv_session.pii_from_doc).to be_nil
      end
    end

    context 'when the service provider asks for facial match' do
      before do
        allow(subject).to receive(:resolved_authn_context_result).and_return(
          Component::Parser.new(
            acr_values: Saml::Idp::Constants::IAL_VERIFIED_FACIAL_MATCH_REQUIRED_ACR,
          ).parse,
        )
      end

      it 'is refused unless the wallet ID is let stand in for the selfie' do
        post_ssn

        expect(response).to have_http_status(:conflict)
        expect(JSON.parse(response.body)).to include('error' => 'facial_match_required')
        expect(@analytics).to have_logged_event(
          :idv_digital_evidence_refused, error: 'facial_match_required', evidence: 'mdl_wallet'
        )
      end
    end

    context 'before the agreement' do
      before { subject.idv_session.idv_consent_given_at = nil }

      it 'does not take the evidence' do
        post_ssn

        expect(response).to have_http_status(:conflict)
        expect(JSON.parse(response.body)).to include('error' => 'document_step_not_reached')
      end
    end

    it 'refuses an SSN in the wrong form and does not log it' do
      post_ssn('12-34')

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)).to include('error' => 'ssn_invalid')
      expect(@analytics.events.to_json).not_to include('12-34')
    end

    context 'for a capture session that is not this verification’s' do
      let(:uuid) { DocumentCaptureSession.create!(user:).uuid }

      it 'is not found' do
        post_ssn

        expect(response).to have_http_status(:not_found)
      end
    end

    context 'for a cancelled capture session' do
      before { document_capture_session.update!(cancelled_at: Time.zone.now) }

      it 'is gone' do
        post_ssn

        expect(response).to have_http_status(:gone)
      end
    end
  end

  describe '#address' do
    let(:evidence) { Idv::DigitalEvidence::PASSPORT_CHIP }
    let(:pii) do
      Pii::Passport.new(**Idp::Constants::MOCK_IDV_APPLICANT_WITH_PASSPORT.slice(*Pii::Passport.members))
    end

    it 'asks a passport holder for an address after the SSN, and takes it' do
      post_ssn
      expect(JSON.parse(response.body)).to include('step' => 'address', 'path' => '/verify/address')

      post :address,
           params: {
             document_capture_session_uuid: uuid,
             address1: '1 Main St',
             city: 'Helena',
             state: 'MT',
             zipcode: '59601',
           },
           as: :json

      expect(JSON.parse(response.body)).to include('step' => 'verify_info')
      expect(subject.idv_session.updated_user_address.city).to eq('Helena')
    end

    it 'refuses an address that is not complete' do
      post_ssn
      post :address, params: { document_capture_session_uuid: uuid, city: 'Helena' }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(JSON.parse(response.body)).to include('error' => 'address_invalid')
    end
  end

  describe '#show' do
    it 'takes the evidence and names the SSN step' do
      get :show, params: { document_capture_session_uuid: uuid }

      expect(JSON.parse(response.body)).to include('step' => 'ssn', 'path' => '/verify/ssn')
    end

    context 'when not signed in' do
      before { stub_sign_in_before_2fa(user) }

      it 'says so' do
        get :show, params: { document_capture_session_uuid: uuid }

        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
