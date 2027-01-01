require 'rails_helper'

RSpec.describe DocAuth::Socure::Riskos::DocvResultRequest do
  let(:document_capture_session) do
    create(
      :document_capture_session,
      document_type_requested: Idp::Constants::DocumentTypes::STATE_ID_CARD,
    )
  end
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation/eval-id' }
  let(:evaluation) { SocureRiskosFixtures.evaluation(:docv_completed) }
  let(:document_request) { evaluation['data_enrichments'][0] }
  let(:verification) { evaluation['data_enrichments'][1] }

  subject(:result) { described_class.new(document_capture_session:, eval_id: 'eval-id').fetch }

  before do
    stub_request(:get, evaluation_url).to_return do
      {
        status: 200,
        body: evaluation.to_json,
        headers: { 'Content-Type' => 'application/json' },
      }
    end
  end

  shared_examples 'a failed result without document data' do
    it 'fails with a network error and returns nothing from the document' do
      expect(result).to be_an_instance_of(DocAuth::Response)
      expect(result.success?).to eq(false)
      expect(result.errors).to eq(network: true)
      expect(result.pii_from_doc).to be_nil
      expect(result.to_h.to_json).to_not match(/Jane|Doe|123456789/)
    end
  end

  context 'when the user completed the capture and Socure accepted the document' do
    it 'returns a passing result with the document data' do
      expect(result.success?).to eq(true)
      expect(result.pii_from_doc.to_h).to include(
        first_name: 'Jane',
        last_name: 'Doe',
        dob: Date.new(2000, 5, 1),
        state: 'OH',
        state_id_number: '123456789',
        document_type_received: 'drivers_license',
      )
    end

    it 'logs the RiskOS decision, but no SSN or document details' do
      expect(result.to_h).to include(
        vendor: 'Socure',
        reference_id: '00000011-0000-4000-8000-000000000000',
        decision: { 'name' => 'standard', 'value' => 'accept' },
        socure_riskos: hash_including(workflow: 'docv', decision: 'ACCEPT'),
      )
      expect(result.to_h.to_json).to_not match(/123123123|123456789|Jane|Mertz/)
    end

    context 'when the caller already got the evaluation' do
      subject(:result) do
        described_class.new(
          document_capture_session:,
          eval_id: 'eval-id',
          evaluation: Proofing::Socure::Riskos::Evaluation.new(evaluation),
        ).fetch
      end

      it 'uses it without asking RiskOS again' do
        expect(result.success?).to eq(true)
        expect(WebMock).to_not have_requested(:get, evaluation_url)
      end
    end
  end

  context 'when Socure rejected the document but RiskOS decided ACCEPT' do
    before do
      verification['response']['documentVerification'].merge!(
        'decision' => { 'name' => 'standard', 'value' => 'reject' },
        'reasonCodes' => ['R819'],
      )
    end

    it 'fails with the reason codes' do
      expect(result.to_h[:socure_riskos][:decision]).to eq('ACCEPT')
      expect(result.success?).to eq(false)
      expect(result.errors).to eq(socure: { reason_codes: ['R819'] })
    end
  end

  context 'when the document is not the type the user chose' do
    before do
      document_capture_session.update!(
        document_type_requested: Idp::Constants::DocumentTypes::PASSPORT,
      )
    end

    it 'fails, like the legacy API' do
      allow(IdentityConfig.store).to receive(:doc_auth_passport_vendor_default)
        .and_return(Idp::Constants::Vendors::SOCURE)

      expect(result.errors).to eq(unexpected_id_type: true)
    end
  end

  context 'when the link expired' do
    before { document_request['response']['status'] = 'SESSION_EXPIRED' }

    it_behaves_like 'a failed result without document data'

    it 'logs why the capture did not complete' do
      expect(result.to_h).to include(vendor: 'Socure', vendor_status: 'SESSION_EXPIRED')
    end
  end

  context 'when the user declined consent' do
    before { document_request['response']['status'] = 'CONSENT_DECLINED' }

    it_behaves_like 'a failed result without document data'
  end

  context 'when the capture step was skipped' do
    before { evaluation['data_enrichments'].insert(1, document_request.merge('response' => nil)) }

    it_behaves_like 'a failed result without document data'
  end

  context 'when the user has not finished yet' do
    let(:evaluation) { SocureRiskosFixtures.evaluation(:docv_paused) }

    it_behaves_like 'a failed result without document data'

    it 'logs that the capture is pending' do
      expect(result.to_h[:vendor_status]).to eq('CAPTURE_PENDING')
    end
  end

  context 'when the verification step failed' do
    before do
      verification.merge!(
        'status_code' => 500,
        'response' => { 'response' => { referenceId: 'failed-id', msg: 'Try again' }.to_json },
      )
    end

    it_behaves_like 'a failed result without document data'

    it 'reports the error' do
      expect(NewRelic::Agent).to receive(:notice_error).with(Proofing::Socure::Riskos::CheckFailedError)
      expect(result.exception.message).to eq('Try again (500)')
      expect(result.to_h).to include(vendor_status: 500, reference_id: 'failed-id')
    end
  end

  context 'when RiskOS is unavailable' do
    before { stub_request(:get, evaluation_url).to_return(status: 503) }

    subject(:result) do
      described_class.new(document_capture_session:, eval_id: 'eval-id', max_retries: 0).fetch
    end

    it_behaves_like 'a failed result without document data'

    it 'logs the HTTP status, and does not retry when the caller cannot wait' do
      expect(result.to_h).to include(vendor_status: 503)
      expect(WebMock).to have_requested(:get, evaluation_url).once
    end
  end

  context 'when RiskOS times out' do
    before { stub_request(:get, evaluation_url).to_timeout }

    it_behaves_like 'a failed result without document data'
  end
end
