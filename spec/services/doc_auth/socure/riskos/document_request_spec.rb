require 'rails_helper'

RSpec.describe DocAuth::Socure::Riskos::DocumentRequest do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:document_type_requested) { Idp::Constants::DocumentTypes::STATE_ID_CARD }
  let(:document_capture_session) do
    create(:document_capture_session, document_type_requested:, issuer: 'an-issuer')
  end
  let(:user) { document_capture_session.user }
  let(:liveness_checking_required) { false }
  let(:language) { :en }
  let(:fixture) { :docv_paused }
  let(:status) { 201 }

  subject(:request) do
    described_class.new(
      customer_user_id: user.uuid,
      redirect_url: 'https://idp.test/verify/return',
      language:,
      liveness_checking_required:,
      document_capture_session:,
    )
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_docv_use_case_key_id_only: 'id_only',
      socure_riskos_docv_use_case_key_id_w_selfie: 'id_w_selfie',
    )
    stub_request(:post, evaluation_url).to_return do
      {
        status:,
        body: SocureRiskosFixtures.evaluation(fixture).to_json,
        headers: { 'Content-Type' => 'application/json' },
      }
    end
  end

  def sent_individual
    body = nil
    expect(WebMock).to(have_requested(:post, evaluation_url).with { |req| body = req.body })
    JSON.parse(body, symbolize_names: true)[:data][:individual]
  end

  describe '#fetch' do
    it 'returns the capture link and token like the legacy request, plus the eval_id' do
      expect(request.fetch).to eq(
        referenceId: '00000005-0000-4000-8000-000000000000',
        data: {
          docvTransactionToken: '00000004-0000-4000-8000-000000000000',
          url: 'https://verify.socure.test/#/dv/00000004-0000-4000-8000-000000000000',
        },
        eval_id: '00000003-0000-4000-8000-000000000000',
      )
    end

    it 'sends no name, phone or address, since we do not know them yet' do
      request.fetch

      expect(sent_individual).to eq(
        email: user.last_sign_in_email_address.email,
        docv: {
          config: {
            document_type: 'license',
            redirect: { method: 'GET', url: 'https://idp.test/verify/return' },
            language: 'en',
            use_case_key: 'id_only',
          },
        },
      )
      expect(WebMock).to(
        have_requested(:post, evaluation_url).with do |req|
          body = JSON.parse(req.body)
          expect(body['workflow']).to eq('docv')
          expect(body['data']['custom']).to eq('customer_user_id' => user.uuid)
        end,
      )
    end

    context 'when a selfie is required' do
      let(:liveness_checking_required) { true }

      it 'uses the flow with a selfie' do
        request.fetch

        expect(sent_individual[:docv][:config][:use_case_key]).to eq('id_w_selfie')
      end
    end

    context 'when the user chose a passport and Chinese' do
      let(:document_type_requested) { Idp::Constants::DocumentTypes::PASSPORT }
      let(:language) { :zh }

      it 'sends the same document type and language codes as the legacy request' do
        request.fetch

        expect(sent_individual[:docv][:config])
          .to include(document_type: 'passport', language: 'zh-cn', use_case_key: 'id_only')
      end
    end

    context 'when RiskOS cannot create the link but still decided ACCEPT' do
      let(:fixture) { :docv_request_failed }
      let(:status) { 200 }

      it 'returns a failure without a link' do
        expect(NewRelic::Agent).to receive(:notice_error)

        response = request.fetch

        expect(response).to include(success: false, errors: { network: true })
        expect(response).to_not include(:data, :eval_id)
      end
    end

    context 'when RiskOS times out' do
      before { stub_request(:post, evaluation_url).to_timeout }

      it 'returns a failure without a link' do
        expect(request.fetch).to include(
          success: false,
          exception: an_instance_of(Proofing::TimeoutError),
        )
      end

      it 'gives up before our own page limit, so that the user gets the error page' do
        expect_any_instance_of(Proofing::Socure::Riskos::Client).to receive(:create_evaluation)
          .with(hash_including(timeout: described_class::TIMEOUT_IN_SECONDS)).and_call_original
        expect(described_class::TIMEOUT_IN_SECONDS)
          .to be < IdentityConfig.store.rack_timeout_service_timeout_seconds

        request.fetch
      end
    end
  end

  describe '.available_for?' do
    subject(:available) do
      described_class.available_for?(document_capture_session:, liveness_checking_required:)
    end

    it { is_expected.to eq(true) }

    context 'when the flow for this capture is not configured' do
      before do
        allow(IdentityConfig.store).to receive(:socure_riskos_docv_use_case_key_id_only)
          .and_return('')
      end

      it { is_expected.to eq(false) }

      it 'does not affect captures that use the other flow' do
        expect(
          described_class.available_for?(
            document_capture_session:,
            liveness_checking_required: true,
          ),
        ).to eq(true)
      end
    end

    context 'when the user chose a mobile driver license' do
      let(:document_type_requested) { Idp::Constants::DocumentTypes::MDL }

      it { is_expected.to eq(false) }
    end

    context 'when the service provider receives document images' do
      before do
        allow(IdentityConfig.store).to receive_messages(
          document_images_sharing_enabled: true,
          document_images_sharing_service_providers: ['an-issuer'],
        )
      end

      it { is_expected.to eq(false) }
    end

    context 'when the local Socure mock is in use' do
      before { allow(DocAuth::Mock::Socure.instance).to receive(:enabled?).and_return(true) }

      it { is_expected.to eq(false) }

      context 'when the local RiskOS mock is in use too' do
        before do
          allow(Proofing::Mock::SocureRiskos.instance).to receive(:enabled?).and_return(true)
        end

        it { is_expected.to eq(true) }
      end
    end
  end
end
