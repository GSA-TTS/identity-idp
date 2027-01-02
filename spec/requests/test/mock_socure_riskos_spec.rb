require 'rails_helper'

RSpec.describe 'Test::MockSocureRiskosController' do
  include SocureRiskosMockHelper

  let(:mock) { Proofing::Mock::SocureRiskos.instance }
  let(:client) { Proofing::Socure::Riskos::Client.new(service_name: 'test') }
  let(:user_uuid) { SecureRandom.uuid }
  let(:redirect_url) { 'https://idp.test/back' }

  before { use_socure_riskos_mock }

  def start_capture
    client.create_evaluation(
      workflow: 'docv',
      individual: { docv: { config: { redirect: { method: 'GET', url: redirect_url } } } },
      user_uuid:,
    )
  end

  describe 'a document capture' do
    it 'stays paused until the capture ends, then has a result and images' do
      evaluation = start_capture

      expect(evaluation).to be_paused
      expect(evaluation.capture_request!.body.dig('data', 'url'))
        .to eq(test_mock_socure_riskos_capture_url(eval_id: evaluation.eval_id))
      expect(client.fetch_evaluation(eval_id: evaluation.eval_id)).to be_paused
      expect(client.fetch_documents(eval_id: evaluation.eval_id).status).to eq(204)

      post test_mock_socure_riskos_capture_path(eval_id: evaluation.eval_id),
           params: { outcome: 'pass', capture_status: 'SESSION_COMPLETE' }

      expect(response).to redirect_to(redirect_url)
      completed = client.fetch_evaluation(eval_id: evaluation.eval_id)
      expect(completed).to_not be_paused
      expect(completed).to be_capture_completed
      expect(completed.check!('documentverification').body.dig('documentVerification', 'decision'))
        .to include('value' => 'accept')
      documents = client.fetch_documents(eval_id: evaluation.eval_id)
      expect(documents.headers['Content-Type']).to include('zip')
    end

    it 'sends the webhook that RiskOS sends when the evaluation completes' do
      evaluation = start_capture
      create(:document_capture_session, socure_riskos_eval_id: evaluation.eval_id)
      allow(IdentityConfig.store).to receive_messages(
        socure_docv_enabled: true,
        ruby_workers_idv_enabled: false,
      )
      allow(SocureRiskosEvaluationJob).to receive(:perform_now)

      post test_mock_socure_riskos_capture_path(eval_id: evaluation.eval_id),
           params: { outcome: 'pass', capture_status: 'SESSION_COMPLETE' }

      expect(SocureRiskosEvaluationJob).to have_received(:perform_now)
        .with(hash_including(eval_id: evaluation.eval_id))
    end

    it 'fails the document check when asked to' do
      evaluation = start_capture

      post test_mock_socure_riskos_capture_path(eval_id: evaluation.eval_id),
           params: { outcome: 'fail', capture_status: 'SESSION_COMPLETE' }

      completed = client.fetch_evaluation(eval_id: evaluation.eval_id)
      expect(completed.analytics_attributes[:decision]).to eq('REJECT')
      expect(completed.check!('documentverification').body.dig('documentVerification', 'decision'))
        .to include('value' => 'reject')
    end

    it 'can let the link expire' do
      evaluation = start_capture

      post test_mock_socure_riskos_capture_path(eval_id: evaluation.eval_id),
           params: { capture_status: 'SESSION_EXPIRED' }

      completed = client.fetch_evaluation(eval_id: evaluation.eval_id)
      expect(completed).to_not be_paused
      expect(completed.capture_status).to eq('SESSION_EXPIRED')
    end
  end

  describe 'KYC and Phone Risk' do
    it 'returns the outcome set on the page' do
      post test_mock_socure_riskos_path,
           params: { outcomes: { kyc: 'fail', phone_risk: 'review', docv: 'pass' } }
      expect(response).to redirect_to(test_mock_socure_riskos_url)

      kyc = client.create_evaluation(workflow: 'kyc', individual: {}, user_uuid:)
      phone = client.create_evaluation(workflow: 'phone_risk', individual: {}, user_uuid:)

      expect(kyc.analytics_attributes[:decision]).to eq('REJECT')
      expect(kyc.check!('kycplus').body.dig('kycPlus', 'fieldValidations').values.uniq)
        .to eq([0.01])
      expect(phone.analytics_attributes[:decision]).to eq('REVIEW')
      expect(phone.check!('phonerisk').body.dig('phoneRisk', 'score')).to eq(0.01)
    end

    it 'shows the outcomes page' do
      get test_mock_socure_riskos_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Test RiskOS Configuration')
    end
  end

  it 'answers like RiskOS for an unknown evaluation' do
    expect { client.fetch_evaluation(eval_id: 'unknown', max_retries: 0) }
      .to raise_error(Proofing::Socure::Riskos::RequestError) { |err| expect(err.status).to eq(400) }
  end

  context 'when RiskOS calls do not go to the mock' do
    before do
      allow(IdentityConfig.store).to receive(:socure_riskos_base_url)
        .and_return('https://riskos.sandbox.socure.test')
    end

    it 'is not available' do
      expect { get test_mock_socure_riskos_path }.to raise_error(ActionController::RoutingError)
    end
  end

  context 'in production' do
    before { allow(Rails.env).to receive(:production?).and_return(true) }

    it 'is not available' do
      expect(mock).to_not be_enabled
      expect { get test_mock_socure_riskos_path }.to raise_error(ActionController::RoutingError)
    end
  end
end
