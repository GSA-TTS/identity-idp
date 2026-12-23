require 'rails_helper'

RSpec.describe Proofing::Clear1::Requests::ResultRequest do
  let(:verification_session_id) { Faker::Internet.uuid }
  let(:idv_clear1_api_base_url) { 'https://fake-clear1.test' }

  subject(:session_request) do
    described_class.new(verification_session_id:)
  end

  it_behaves_like 'an implemented GET DocAuth::Request'

  before do
    allow(IdentityConfig.store).to receive(:idv_clear1_api_base_url)
      .and_return(idv_clear1_api_base_url)
  end

  describe '#fetch' do
    let(:endpoint) do
      "#{idv_clear1_api_base_url}/v1/verification_sessions/#{verification_session_id}"
    end

    before do
      stub_request(:get, endpoint).and_return(status: 200, body: { success: true }.to_json)
    end

    it 'returns a clear1 response' do
      expect(subject.fetch).to be_an_instance_of(Proofing::Clear1::Response)
    end
  end
end
