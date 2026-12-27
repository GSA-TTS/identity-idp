require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::Requests::PhoneRiskRequest do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:applicant) do
    {
      first_name: 'Jane',
      last_name: 'Sample',
      phone: '2025550147',
      email: 'jane.sample@example.com',
      address1: '1 Main St',
      address2: 'Apt 2',
      city: 'Bellevue',
      state: 'WA',
      zipcode: '98390-1234',
    }
  end

  subject(:request) do
    described_class.new(
      config: Proofing::Socure::IdPlus::Config.new(user_uuid: 'user-uuid'),
      input: Proofing::Socure::IdPlus::Input.new(applicant),
    )
  end

  before do
    stub_request(:post, evaluation_url).to_return(
      status: 200,
      body: SocureRiskosFixtures.evaluation(:phone_risk).to_json,
      headers: { 'Content-Type' => 'application/json' },
    )
  end

  describe '#send_request' do
    it 'sends the same values as the legacy request to the Phone Risk workflow' do
      expect(request.send_request).to be_a(Proofing::Socure::Riskos::Responses::PhoneRiskResponse)
      expect(WebMock).to(
        have_requested(:post, evaluation_url).with do |req|
          expect(JSON.parse(req.body, symbolize_names: true)).to include(
            workflow: 'phone_risk',
            data: {
              custom: { customer_user_id: 'user-uuid' },
              individual: {
                given_name: 'Jane',
                family_name: 'Sample',
                phone_number: '2025550147',
                email: 'jane.sample@example.com',
                address: {
                  line_1: '1 Main St',
                  line_2: 'Apt 2',
                  locality: 'Bellevue',
                  major_admin_division: 'WA',
                  postal_code: '98390-1234',
                  country: 'US',
                },
              },
            },
          )
        end,
      )
    end

    context 'when optional values are missing' do
      let(:applicant) { { phone: '2025550147', address2: '', email: nil } }

      it 'leaves them out' do
        expect(request.individual).to eq(phone_number: '2025550147', address: { country: 'US' })
      end
    end
  end
end
