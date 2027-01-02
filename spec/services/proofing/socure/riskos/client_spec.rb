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

  # @return [Array<Integer>] the timeout of each request, filled in as they are sent
  def record_timeouts
    [].tap do |timeouts|
      allow_any_instance_of(Faraday::Adapter::NetHttp).to receive(:call)
        .and_wrap_original do |original, env|
          timeouts << env.request.timeout
          original.call(env)
        end
    end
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

      expect { evaluation }.to raise_error(Proofing::Socure::Riskos::RequestError)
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

      expect { evaluation }.to raise_error(Proofing::Socure::Riskos::RequestError) do |error|
        expect(error.message).to eq('invalid request payload (400)')
        expect(error.status).to eq(400)
        expect(error).to_not be_retryable
      end
    end

    it 'raises an error when the response is not an evaluation' do
      stub_request(:post, evaluation_url)
        .to_return(status: 200, body: '<html></html>', headers: { 'Content-Type' => 'text/html' })

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::RequestError, 'Unexpected response from RiskOS (200)'
      )
    end

    it 'raises an error when the connection fails' do
      stub_request(:post, evaluation_url).to_raise(Faraday::ConnectionFailed)

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::RequestError, 'RiskOS request failed'
      ) { |error| expect(error).to be_retryable }
    end

    it 'raises a timeout error when RiskOS does not answer in time' do
      stub_request(:post, evaluation_url).to_timeout

      expect { evaluation }.to raise_error(Proofing::TimeoutError)
    end

    it 'waits as long as Socure recommends, unless the caller cannot' do
      stub_request(:post, evaluation_url)
        .to_return(status: 200, body: evaluation_body, headers: json_headers)
      timeouts = record_timeouts

      evaluation
      client.create_evaluation(workflow: 'docv', individual: {}, user_uuid: 'uuid', timeout: 10)

      expect(timeouts).to eq([30, 10])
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
        Proofing::Socure::Riskos::RequestError, 'RiskOS request failed (503)'
      )
      expect(WebMock).to have_requested(:get, "#{evaluation_url}/eval-id").times(3)
    end

    it 'reports each retry, so that brief problems can be told apart from failures' do
      stub_request(:get, "#{evaluation_url}/eval-id")
        .to_return({ status: 503 }, { status: 200, body: evaluation_body, headers: json_headers })
      expect(NewRelic::Agent).to receive(:notice_error).once.with(
        an_instance_of(Faraday::RetriableResponse),
        custom_params: { retry: 0, service_name: 'socure_riskos_test' },
      )

      evaluation
    end

    it 'does not retry when the caller cannot wait' do
      stub_request(:get, "#{evaluation_url}/eval-id").to_return(status: 503)

      expect { client.fetch_evaluation(eval_id: 'eval-id', max_retries: 0) }.to raise_error(
        Proofing::Socure::Riskos::RequestError,
      ) { |error| expect(error).to be_retryable }
      expect(WebMock).to have_requested(:get, "#{evaluation_url}/eval-id").once
    end

    it 'has a shorter timeout than starting an evaluation' do
      stub_request(:get, "#{evaluation_url}/eval-id")
        .to_return(status: 200, body: evaluation_body, headers: json_headers)
      timeouts = record_timeouts

      evaluation

      expect(timeouts).to eq([5])
    end

    context 'when RiskOS limits our requests' do
      let(:body) { { error: 'rate_limit_exceeded' } }
      let(:headers) { json_headers }

      let(:rate_limit_error) do
        stub_request(:get, "#{evaluation_url}/eval-id")
          .to_return(status: 429, body: body.to_json, headers:)
        evaluation
      rescue Proofing::Socure::Riskos::RequestError => error
        error
      end

      it 'does not retry right away, and leaves that to the caller' do
        expect(rate_limit_error).to be_retryable
        expect(rate_limit_error.message).to eq('rate_limit_exceeded (429)')
        expect(WebMock).to have_requested(:get, "#{evaluation_url}/eval-id").once
      end

      it 'has no delay when RiskOS does not give one' do
        expect(rate_limit_error.retry_after).to be_nil
      end

      context 'with a delay in the body' do
        let(:body) { { error: 'rate_limit_exceeded', retry_after_seconds: 3600 } }

        it 'tells the caller how long to wait' do
          expect(rate_limit_error.retry_after).to eq(3600)
        end
      end

      context 'with a delay in the header' do
        let(:headers) { json_headers.merge('X-Retry-After' => '2') }

        it 'tells the caller how long to wait' do
          expect(rate_limit_error.retry_after).to eq(2)
        end
      end
    end

    it 'raises an error when RiskOS does not know the evaluation' do
      stub_request(:get, "#{evaluation_url}/eval-id").to_return(
        status: 400,
        body: { error: "couldn't find evaluation record" }.to_json,
        headers: json_headers,
      )

      expect { evaluation }.to raise_error(
        Proofing::Socure::Riskos::RequestError, "couldn't find evaluation record (400)"
      )
    end
  end

  describe '#fetch_documents' do
    it 'returns the ZIP file' do
      stub_request(:get, "#{evaluation_url}/eval-id/documents")
        .to_return(status: 200, body: 'zip', headers: { 'Content-Type' => 'application/zip' })

      expect(client.fetch_documents(eval_id: 'eval-id').body).to eq('zip')
    end
  end
end
