# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DocAuth::Incode::Requests::OcrDataRequest do
  let(:incode_api_key) { 'test-incode-api-key' }
  let(:incode_api_url) { 'https://fake-incode-api.test/0' }
  let(:incode_request_timeout_in_seconds) { 10 }
  let(:interview_id) { 'interview-123' }
  let(:session_token) { 'incode-jwt-token' }
  let(:endpoint) { "#{incode_api_url}/omni/get/ocr-data" }

  subject(:request) do
    described_class.new(interview_id:, session_token:)
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      incode_api_key:,
      incode_api_url:,
      incode_request_timeout_in_seconds:,
    )
  end

  describe '#fetch' do
    context 'when the request succeeds' do
      let(:ocr_body) { { name: { firstName: 'Testy' }, documentNumber: 'D1234567' } }

      before do
        stub_request(:get, endpoint)
          .with(
            query: { id: interview_id },
            headers: {
              'api-version' => '1.0',
              'x-api-key' => incode_api_key,
              'X-Incode-Hardware-Id' => session_token,
            },
          )
          .to_return(
            status: 200,
            headers: { 'Content-Type' => 'application/json' },
            body: ocr_body.to_json,
          )
      end

      it 'returns a successful result with the parsed body' do
        result = request.fetch

        expect(result.success?).to eq(true)
        expect(result.body).to eq(ocr_body)
      end
    end

    context 'when the API returns a non-200 status' do
      before do
        stub_request(:get, endpoint).with(query: { id: interview_id })
          .to_return(status: 500, body: 'Internal Server Error')
      end

      it 'returns a failure result' do
        expect(NewRelic::Agent).to receive(:notice_error)
          .with(an_instance_of(DocAuth::RequestError))

        result = request.fetch

        expect(result.success?).to eq(false)
        expect(result.body).to be_nil
      end
    end

    context 'when Faraday raises a connection error' do
      before do
        stub_request(:get, endpoint).with(query: { id: interview_id }).to_timeout
      end

      it 'returns a failure result' do
        expect(NewRelic::Agent).to receive(:notice_error)

        result = request.fetch

        expect(result.success?).to eq(false)
      end
    end
  end
end
