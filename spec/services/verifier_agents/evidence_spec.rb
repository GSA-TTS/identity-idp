require 'rails_helper'

RSpec.describe VerifierAgents::Evidence do
  subject(:result) { described_class.new(params: ActionController::Parameters.new(body), nonce: 'n').call }

  let(:mock_enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:verifier_agents_mock_evidence_enabled)
      .and_return(mock_enabled)
  end

  context 'with a document typed in for trying the flow' do
    let(:body) do
      {
        mock_document: {
          type: 'drivers_license',
          first_name: 'Sample',
          last_name: 'Person',
          dob: '1980-01-01',
          document_number: 'D1234567',
          expiration_date: 2.years.from_now.to_date.iso8601,
          address1: '1 Sample St',
          city: 'Sample City',
          state: 'DC',
          zip_code: '20001',
        },
      }
    end

    it 'returns the state ID fields the proofing agent form takes' do
      expect(result).to be_success
      expect(result.document).to include(type: 'drivers_license', issuer: 'DC')
      expect(
        Idv::ProofingAgent::AgentPiiForm.new(
          pii: result.pii.merge(
            email: 'a@example.com', phone: '+12025550123',
            ssn: '900123456'
          )
            .with_indifferent_access,
        ).submit,
      ).to be_success
    end

    context 'when it is not allowed' do
      let(:mock_enabled) { false }

      it 'is refused' do
        expect(result.error).to eq(:evidence_unavailable)
      end
    end

    context 'when it has expired' do
      before { body[:mock_document][:expiration_date] = '2020-01-01' }

      it 'is refused' do
        expect(result.error).to eq(:expired_document)
      end
    end
  end

  context 'with an mDL read in person while that is off' do
    let(:body) { { mdl_proximity: { device_response: 'AA==', session_transcript: 'AA==' } } }

    it 'is refused' do
      expect(result.error).to eq(:evidence_unavailable)
    end
  end

  context 'with nothing' do
    let(:body) { { other: 1 } }

    it 'is malformed' do
      expect(result.error).to eq(:malformed)
    end
  end
end
