require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::Client do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:evaluation_body) { SocureRiskosFixtures.evaluation(:phone_risk).to_json }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

  subject(:client) { described_class.new(service_name: 'socure_riskos_test') }

  before do
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_api_key: 'riskos-key',
      socure_riskos_api_version: '2025-01-01.orion',
    )
  end

  describe '#create_evaluation' do
    subject(:evaluation) do
      client.create_evaluation(
        workflow: 'phone_risk',
        individual: { phone_number: '+12025550147' },
        user_uuid: 'user-uuid',
      )
    end

    it 'sends the workflow, a unique ID and the user to RiskOS', :freeze_time do
      stub_request(:post, evaluation_url)
        .to_return(status: 200, body: evaluation_body, headers: json_headers)
      allow(SecureRandom).to receive(:uuid).and_return('request-id')

      expect(evaluation.eval_id).to eq('00000003-0000-4000-8000-000000000000')
      expect(WebMock).to have_requested(:post, evaluation_url).with(
        headers: {
          'Authorization' => 'Bearer riskos-key',
          'X-API-Version' => '2025-01-01.orion',
        },
        body: {
          id: 'request-id',
          timestamp: Time.zone.now.utc.iso8601(3),
          workflow: 'phone_risk',
          data: {
            individual: { phone_number: '+12025550147' },
            custom: { customer_user_id: 'user-uuid' },
          },
        },
      )
    end

    it 'returns a paused evaluation' do
      stub_request(:post, evaluation_url).to_return(
        status: 201,
        body: { eval_id: 'paused-id', eval_status: 'evaluation_paused' }.to_json,
        headers: json_headers,
      )

      expect(evaluation).to be_paused
    end

    it 'does not retry, since that would start another evaluation' do
      stub_request(:post, evaluation_url).to_return(status: 503)

      expect { evaluation }.to raise_error(Proofing::Socure::Riskos::Error)
      expect(WebMock).to have_requested(:post, evaluation_url).once
    end

    it 'raises an error without the submitted values when RiskOS rejects the request' do
      stub_request(:post, evaluation_url).to_return(
        status: 400,
        body: {
          error: 'invalid request payload',
          code: 'INVALID_REQUEST',
          invalid_args: [{ field: 'PhoneNumber', value: '+12025550147', tag: 'e164' }],
        }.to_json,
        headers: json_headers,
      )

      expect { evaluation }.to raise_error(Proofing::Socure::Riskos::Error) do |error|
        expect(error.message).to eq('invalid request payload (400)')
        expect(error.status).to eq(400)
      end
    end

    it 'raises an error when the response is not an evaluation' do
      stub_request(:post, evaluation_url)
        .to_return(status: 200, body: '<html></html>', headers: { 'Content-Type' => 'text/html' })

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::Error, 'Unexpected response from RiskOS (200)'
      )
    end

    it 'raises an error when the connection fails' do
      stub_request(:post, evaluation_url).to_raise(Faraday::ConnectionFailed)

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::Error, 'RiskOS request failed'
      )
    end

    it 'raises a timeout error when RiskOS does not answer in time' do
      stub_request(:post, evaluation_url).to_timeout

      expect { evaluation }.to raise_error(Proofing::TimeoutError)
    end
  end

  describe '#fetch_evaluation' do
    subject(:evaluation) { client.fetch_evaluation(eval_id: 'eval-id') }

    before do
      stub_const(
        'Proofing::Socure::Riskos::Client::RETRY_OPTIONS',
        described_class::RETRY_OPTIONS.merge(interval: 0),
      )
    end

    it 'returns the evaluation' do
      stub_request(:get, "#{evaluation_url}/eval-id")
        .to_return(status: 200, body: evaluation_body, headers: json_headers)

      expect(evaluation.eval_id).to eq('00000003-0000-4000-8000-000000000000')
    end

    it 'retries when RiskOS is briefly unavailable' do
      stub_request(:get, "#{evaluation_url}/eval-id")
        .to_return({ status: 503 }, { status: 200, body: evaluation_body, headers: json_headers })

      expect(evaluation.eval_id).to eq('00000003-0000-4000-8000-000000000000')
    end

    it 'raises an error once the retries run out' do
      stub_request(:get, "#{evaluation_url}/eval-id").to_return(status: 503)

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::Error, 'RiskOS request failed (503)'
      )
      expect(WebMock).to have_requested(:get, "#{evaluation_url}/eval-id").times(3)
    end

    it 'raises an error when RiskOS does not know the evaluation' do
      stub_request(:get, "#{evaluation_url}/eval-id").to_return(
        status: 400,
        body: { error: "couldn't find evaluation record" }.to_json,
        headers: json_headers,
      )

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::Error, "couldn't find evaluation record (400)"
      )
    end
  end
end
