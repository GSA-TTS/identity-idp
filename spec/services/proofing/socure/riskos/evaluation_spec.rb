require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::Evaluation do
  let(:fixture) { :phone_risk }
  let(:body) { SocureRiskosFixtures.evaluation(fixture) }

  subject(:evaluation) { described_class.new(body) }

  describe '#check!' do
    it 'returns the check whose body matches the legacy API response' do
      check = evaluation.check!('phonerisk')

      expect(check.body.keys).to match_array(
        %w[customerProfile namePhoneCorrelation phoneRisk referenceId],
      )
      expect(check.reference_id).to eq('00000005-0000-4000-8000-000000000000')
    end

    it 'finds a check that runs any of the given modules' do
      expect(evaluation.check!('kyc', 'phonerisk').modules).to eq(['phonerisk'])
    end

    it 'raises an error when the check is missing' do
      expect { evaluation.check!('kyc', 'kycplus') }.to raise_error(
        Proofing::Socure::Riskos::CheckFailedError, 'No kyc or kycplus result in evaluation'
      )
    end

    it 'returns the last check when a workflow runs the same one twice' do
      first = body['data_enrichments'][0]
      body['data_enrichments'] << first.deep_dup.tap do |last|
        last['response']['referenceId'] = 'last-reference-id'
      end

      expect(evaluation.check!('phonerisk').reference_id).to eq('last-reference-id')
    end

    context 'when the check failed but RiskOS still decided ACCEPT' do
      let(:fixture) { :phone_risk_check_failed }

      it 'raises an error with the details Socure gave' do
        expect(evaluation.analytics_attributes[:decision]).to eq('ACCEPT')
        expect { evaluation.check!('phonerisk') }.to raise_error(
          Proofing::Socure::Riskos::CheckFailedError,
        ) do |error|
          expect(error.message).to start_with('Invalid request.').and end_with('(400)')
          expect(error.check_status).to eq(400)
          expect(error.reference_id).to eq('failed-reference-id')
          expect(error.evaluation).to be(evaluation)
        end
      end
    end

    context 'when the failed check has no readable error' do
      before do
        body['data_enrichments'][0].merge!('status_code' => 500, 'response' => nil)
      end

      it 'raises an error with a generic message' do
        expect { evaluation.check!('phonerisk') }.to raise_error(
          Proofing::Socure::Riskos::CheckFailedError, 'Check did not complete (500)'
        )
      end
    end

    context 'when the evaluation has no checks' do
      let(:body) { { 'eval_id' => 'eval-id' } }

      it 'raises an error' do
        expect { evaluation.check!('phonerisk') }.to raise_error(Proofing::Socure::Riskos::CheckFailedError)
      end
    end
  end

  describe '#capture_request!' do
    it 'returns the step with the capture link' do
      evaluation = described_class.new(SocureRiskosFixtures.evaluation(:docv_paused))

      expect(evaluation.capture_request!.body['data']).to include('url', 'docvTransactionToken')
    end

    it 'raises an error when the link could not be created' do
      evaluation = described_class.new(SocureRiskosFixtures.evaluation(:docv_request_failed))

      expect { evaluation.capture_request! }.to raise_error(
        Proofing::Socure::Riskos::Error, 'Invalid Request (400)'
      )
    end

    it 'raises an error when the workflow has no capture' do
      expect { evaluation.capture_request! }.to raise_error(
        Proofing::Socure::Riskos::Error, 'No document request result in evaluation'
      )
    end
  end

  describe '#capture_completed?' do
    {
      docv_completed: ['SESSION_COMPLETE', true],
      docv_paused: [nil, false],
      docv_request_failed: ['Error', false],
      phone_risk: [nil, false],
    }.each do |name, (status, completed)|
      it "is #{completed} for #{name}" do
        evaluation = described_class.new(SocureRiskosFixtures.evaluation(name))

        expect(evaluation.capture_status).to eq(status)
        expect(evaluation.capture_completed?).to eq(completed)
      end
    end

    it 'is false when the link expired' do
      body = SocureRiskosFixtures.evaluation(:docv_completed)
      body['data_enrichments'][0]['response']['status'] = 'SESSION_EXPIRED'

      expect(described_class.new(body).capture_completed?).to eq(false)
    end
  end

  describe '#paused?' do
    it 'is false for a completed evaluation' do
      expect(evaluation).to_not be_paused
    end

    it 'is true while RiskOS waits for the user' do
      body['eval_status'] = 'evaluation_paused'

      expect(evaluation).to be_paused
    end
  end

  describe '#completed?' do
    it 'is true for a completed evaluation' do
      expect(evaluation).to be_completed
    end

    it 'is false while RiskOS is still running' do
      body['eval_status'] = 'evaluation_in_process'

      expect(evaluation).to_not be_completed
    end
  end

  describe '#analytics_attributes' do
    it 'returns the RiskOS decision without any submitted or returned PII' do
      expect(evaluation.analytics_attributes).to eq(
        eval_id: '00000003-0000-4000-8000-000000000000',
        workflow: 'phone_risk',
        workflow_version: '2.7.0',
        decision: 'ACCEPT',
        tags: ['Accept'],
      )
    end
  end
end
