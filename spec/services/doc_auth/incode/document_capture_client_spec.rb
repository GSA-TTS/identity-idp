# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DocAuth::Incode::DocumentCaptureClient do
  let(:incode_api_key) { 'test-incode-api-key' }
  let(:incode_api_url) { 'https://fake-incode-api.test/0' }
  let(:incode_request_timeout_in_seconds) { 10 }
  let(:interview_id) { 'interview-123' }
  let(:session_token) { 'incode-jwt-token' }
  let(:ocr_endpoint) { "#{incode_api_url}/omni/get/ocr-data" }
  let(:score_endpoint) { "#{incode_api_url}/omni/get/score" }

  subject(:client) { described_class.new(interview_id:, session_token:) }

  before do
    allow(IdentityConfig.store).to receive_messages(
      incode_api_key:,
      incode_api_url:,
      incode_request_timeout_in_seconds:,
    )
  end

  def stub_ocr(status: 200, body: { name: { firstName: 'Testy' }, typeOfId: 'DriversLicense' })
    stub_request(:get, ocr_endpoint).with(query: { id: interview_id })
      .to_return(status:, headers: { 'Content-Type' => 'application/json' }, body: body.to_json)
  end

  def stub_score(status: 200, body: { idValidation: { overall: { status: 'OK' } } })
    stub_request(:get, score_endpoint).with(query: { id: interview_id })
      .to_return(status:, headers: { 'Content-Type' => 'application/json' }, body: body.to_json)
  end

  describe '#fetch' do
    context 'when both requests succeed' do
      before do
        stub_ocr
        stub_score
      end

      it 'returns a DocumentCaptureResponse with the parsed PII' do
        response = client.fetch

        expect(response).to be_a(DocAuth::Incode::Responses::DocumentCaptureResponse)
        expect(response.success?).to eq(true)
        expect(response.pii_from_doc.first_name).to eq('Testy')
      end
    end

    context 'when the OCR request fails' do
      before do
        stub_ocr(status: 500)
        stub_score
        allow(NewRelic::Agent).to receive(:notice_error)
      end

      it 'returns a failed network response' do
        response = client.fetch

        expect(response.success?).to eq(false)
        expect(response.errors).to eq(network: true)
      end

      it 'does not make the score request' do
        client.fetch

        expect(a_request(:get, score_endpoint).with(query: { id: interview_id }))
          .not_to have_been_made
      end
    end

    context 'when the score request fails' do
      before do
        stub_ocr
        stub_score(status: 500)
        allow(NewRelic::Agent).to receive(:notice_error)
      end

      it 'returns a failed network response' do
        response = client.fetch

        expect(response.success?).to eq(false)
        expect(response.errors).to eq(network: true)
      end
    end
  end
end
