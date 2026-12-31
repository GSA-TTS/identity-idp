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
    if evidence == Idv::DigitalEvidence::PASSPORT_CHIP
      document_capture_session.request_passport_book!
    else
      document_capture_session.request_wallet_id!
    end
    document_capture_session.store_result_from_response(
      DocAuth::Response.new(success: true, pii_from_doc: pii, extra: { vendor: 'DigitalId' }),
      attempt: 1,
      digital_id:,
      digital_evidence: evidence,
      mrz_response: DocAuth::Response.new(success: true),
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
    let(:digital_id) { nil }
    let(:pii) do
      Pii::Passport.new(**Idp::Constants::MOCK_IDV_APPLICANT_WITH_PASSPORT.slice(*Pii::Passport.members))
    end

    before { document_capture_session.store_selfie_status(:success) }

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

  # NIST SP 800-63A-4 section 4.2.6: each piece of evidence is taken only with a
  # way to verify the person to it, and the pathway is recorded.
  describe 'IAL2 verification pathways' do
    let(:facial_match_flag) { false }
    let(:platform_issuers) { [] }

    before do
      allow(IdentityConfig.store).to receive_messages(
        digital_id_satisfies_facial_match: facial_match_flag,
        digital_id_platform_id_issuers: platform_issuers,
      )
    end

    context 'with a state mDL from a wallet' do
      let(:facial_match_flag) { true }

      it 'takes it with no selfie and records the digital evidence pathway (4.2.6.2)' do
        post_ssn

        expect(response).to have_http_status(:ok)
        expect(subject.idv_session.verification_pathway).to eq('digital_evidence')
        expect(Idv::ProofingComponents.new(idv_session: subject.idv_session).to_h).to include(
          digital_evidence: 'mdl_wallet', verification_pathway: 'digital_evidence',
        )
        expect(@analytics).to have_logged_event(
          :idv_digital_evidence_accepted, evidence: 'mdl_wallet', pathway: 'digital_evidence'
        )
      end

      context 'while the digital evidence pathway is not accepted' do
        let(:facial_match_flag) { false }

        it 'takes it as before, with no pathway recorded' do
          post_ssn

          expect(response).to have_http_status(:ok)
          expect(subject.idv_session.verification_pathway).to be_nil
        end
      end

      context 'that names no expiry' do
        let(:pii) do
          Pii::StateId.new(
            **Idp::Constants::MOCK_IDV_APPLICANT, state_id_expiration: nil,
                                                  document_type_received: Idp::Constants::DocumentTypes::MDL
          )
        end

        it 'is refused' do
          post_ssn

          expect(response).to have_http_status(:conflict)
          expect(JSON.parse(response.body)).to include('error' => 'expiry_missing')
        end
      end
    end

    context 'with an ID a wallet platform made from a passport' do
      let(:facial_match_flag) { true }
      let(:evidence) { Idv::DigitalEvidence::PLATFORM_WALLET_ID }
      let(:digital_id) do
        { format: 'openid4vp_dc_api', doc_type: 'org.iso.23220.photoid.1', issuer: '/CN=Platform' }
      end

      it 'is refused while its issuer is not named' do
        post_ssn

        expect(response).to have_http_status(:conflict)
        expect(JSON.parse(response.body)).to include('error' => 'issuer_not_accepted')
        expect(subject.idv_session.pii_from_doc).to be_nil
      end

      context 'when Login.gov names its issuer' do
        let(:platform_issuers) { ['/CN=Platform'] }

        it 'is taken by the digital evidence pathway' do
          post_ssn

          expect(response).to have_http_status(:ok)
          expect(subject.idv_session.verification_pathway).to eq('digital_evidence')
        end
      end
    end

    context 'with a passport chip read' do
      let(:evidence) { Idv::DigitalEvidence::PASSPORT_CHIP }
      let(:digital_id) { nil }
      let(:pii) do
        Pii::Passport.new(
          **Idp::Constants::MOCK_IDV_APPLICANT_WITH_PASSPORT.slice(*Pii::Passport.members),
        )
      end
      let(:portrait) { PassportChip::Portrait.new(image: "\xFF\xD8\xFFchip".b, format: 'jpeg') }
      let(:comparison) { FaceMatch::Result.new(match: true, live: true, score: 0.99, vendor: 'spec') }
      let(:adapter) do
        instance_double(
          FaceMatch::Adapters::SelfHosted,
          capture_kind: nil, begin_capture: nil, compare: comparison,
        )
      end

      before do
        allow(FaceMatch).to receive(:adapter).and_return(adapter)
        allow(controller).to receive(:app_attested?).and_return(true)
        PassportChip::StoredPortrait.keep(uuid, portrait)
      end

      it 'is never taken alone, and names the selfie step (4.2.6.3)' do
        post_ssn

        expect(response).to have_http_status(:conflict)
        expect(JSON.parse(response.body)).to include(
          'error' => 'selfie_required', 'step' => 'selfie',
          'path' => '/verify/digital_evidence/selfie'
        )
        expect(subject.idv_session.pii_from_doc).to be_nil
      end

      it 'names the selfie step when asked where the person is' do
        get :show, params: { document_capture_session_uuid: uuid }

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)).to include('step' => 'selfie')
      end

      it 'is taken once the selfie matches the chip photo, recording the biometric pathway' do
        get :selfie_capture, params: { document_capture_session_uuid: uuid }
        body = JSON.parse(response.body)
        expect(body).to include('step' => 'selfie', 'nonce' => a_kind_of(String))

        post :selfie,
             params: {
               document_capture_session_uuid: uuid,
               nonce: body['nonce'],
               selfie: { image: Base64.strict_encode64('face') },
             },
             as: :json

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)).to include('step' => 'ssn', 'evidence' => 'passport_chip')
        expect(adapter).to have_received(:compare).with(
          reference: portrait.image, probe: 'face', capture: nil,
        )
        expect(subject.idv_session.selfie_check_performed).to eq(true)
        expect(subject.idv_session.verification_pathway).to eq('biometric')
        expect(@analytics).to have_logged_event(
          :idv_digital_evidence_accepted, evidence: 'passport_chip', pathway: 'biometric'
        )
      end

      context 'when the faces do not match' do
        let(:comparison) { FaceMatch::Result.new(match: false, live: true, vendor: 'spec') }

        it 'is refused and the evidence is not taken' do
          get :selfie_capture, params: { document_capture_session_uuid: uuid }
          nonce = JSON.parse(response.body)['nonce']
          post :selfie,
               params: {
                 document_capture_session_uuid: uuid,
                 nonce:,
                 selfie: { image: Base64.strict_encode64('face') },
               },
               as: :json

          expect(response).to have_http_status(:unprocessable_content)
          expect(JSON.parse(response.body)).to include('error' => 'selfie_no_match')
          expect(subject.idv_session.pii_from_doc).to be_nil
        end
      end

      it 'takes the selfie with no CSRF token, as the attestation and nonce bind it' do
        ActionController::Base.allow_forgery_protection = true
        get :selfie_capture, params: { document_capture_session_uuid: uuid }
        nonce = JSON.parse(response.body)['nonce']
        post :selfie,
             params: {
               document_capture_session_uuid: uuid,
               nonce:,
               selfie: { image: Base64.strict_encode64('face') },
             },
             as: :json

        expect(response).to have_http_status(:ok)
      ensure
        ActionController::Base.allow_forgery_protection = false
      end

      it 'refuses a selfie with a nonce it did not issue' do
        post :selfie,
             params: {
               document_capture_session_uuid: uuid,
               nonce: 'made up',
               selfie: { image: Base64.strict_encode64('face') },
             },
             as: :json

        expect(JSON.parse(response.body)).to include('error' => 'nonce')
        expect(adapter).not_to have_received(:compare)
      end

      context 'with no face comparison service configured' do
        let(:adapter) { FaceMatch::Adapters::Refusing.new }

        it 'says a visual comparison by a person is needed (4.2.6.1)' do
          post_ssn

          expect(response).to have_http_status(:conflict)
          expect(JSON.parse(response.body)).to include(
            'error' => 'verification_to_evidence_required',
          )
        end
      end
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
