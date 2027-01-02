require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::Requests::KycRequest do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:applicant) do
    {
      first_name: 'Jane',
      last_name: 'Sample',
      ssn: '900-66-1234',
      dob: '1980-05-01',
      phone: '2025550147',
      address1: '1 Main St',
      address2: '',
      city: 'Bellevue',
      state: 'WA',
      zipcode: '98390',
      consent_given_at: '2026-12-27T05:05:00Z',
    }
  end

  subject(:request) do
    described_class.new(
      config: Proofing::Socure::Riskos::Config.new(
        user_uuid: 'user-uuid',
        user_email: 'jane.sample@example.com',
      ),
      input: Proofing::Socure::IdPlus::Input.new(applicant),
    )
  end

  before do
    stub_request(:post, evaluation_url).to_return(
      status: 200,
      body: SocureRiskosFixtures.evaluation(:kyc_plus).to_json,
      headers: { 'Content-Type' => 'application/json' },
    )
  end

  describe '#send_request' do
    it 'sends the same values as the legacy request to the KYC workflow' do
      expect(request.send_request).to be_a(Proofing::Socure::Riskos::Responses::KycResponse)
      expect(WebMock).to(
        have_requested(:post, evaluation_url).with do |req|
          expect(JSON.parse(req.body, symbolize_names: true)).to include(
            workflow: 'kyc',
            data: {
              custom: { customer_user_id: 'user-uuid', country_of_origin: 'US' },
              individual: {
                given_name: 'Jane',
                family_name: 'Sample',
                national_id: '900-66-1234',
                date_of_birth: '1980-05-01',
                phone_number: '2025550147',
                email: 'jane.sample@example.com',
                address: {
                  line_1: '1 Main St',
                  locality: 'Bellevue',
                  major_admin_division: 'WA',
                  postal_code: '98390',
                  country: 'US',
                },
                additional_context: {
                  user_consent: true,
                  consent_timestamp: applicant[:consent_given_at].to_time.iso8601,
                },
              },
            },
          )
        end,
      )
    end

    context 'when the phone and consent time are missing' do
      let(:applicant) { super().except(:phone, :consent_given_at) }

      it 'leaves them out and still sends consent' do
        expect(request.individual).to_not have_key(:phone_number)
        expect(request.individual[:additional_context]).to eq(user_consent: true)
      end
    end
  end
end
