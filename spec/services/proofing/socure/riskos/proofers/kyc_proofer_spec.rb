require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::Proofers::KycProofer do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:evaluation) { SocureRiskosFixtures.evaluation(:kyc_plus) }
  let(:check) { evaluation['data_enrichments'][0] }
  let(:kyc_plus) { check['response']['kycPlus'] }
  let(:analytics) { FakeAnalytics.new }
  let(:is_proofing_agent) { false }

  subject(:result) do
    described_class.new(
      Proofing::Socure::Riskos::Config.new(user_uuid: 'user-uuid', user_email: 'a@example.com'),
      analytics,
      is_proofing_agent:,
    ).proof(first_name: 'Jane', last_name: 'Sample', ssn: '900-66-1234', dob: '1980-05-01')
  end

  before do
    stub_request(:post, evaluation_url).to_return do
      {
        status: 200,
        body: evaluation.to_json,
        headers: { 'Content-Type' => 'application/json' },
      }
    end
  end

  shared_examples 'a passing identity check' do
    it 'returns the same kind of result as the legacy proofer' do
      expect(result).to have_attributes(
        success: true,
        exception: nil,
        vendor_name: 'socure_kyc',
        vendor_id: '00000005-0000-4000-8000-000000000000',
        transaction_id: '00000006-0000-4000-8000-000000000000',
        customer_user_id: 'custom-user-1',
        verified_attributes: %i[address first_name last_name phone ssn dob].to_set,
        source_attribution: ['Alternative Credit', 'County Tax'],
      )
      expect(result.reason_codes.keys).to eq(['I919'])
    end
  end

  context 'when the workflow runs Verify Plus' do
    it_behaves_like 'a passing identity check'

    it 'never stores or logs what Socure knows about the matched person' do
      kyc_plus['bestMatchedEntity'].merge!(
        'ssn' => '900-66-9999',
        'dob' => '1970-01-02',
        'firstName' => 'Matchedfirst',
        'associatedAddresses' => [{ 'streetAddress' => '99 Previous Rd' }],
        'associatedPhoneNumbers' => [{ 'phoneNumber' => '+12025550199' }],
      )

      expect(result.success?).to eq(true)
      expect(analytics).to have_logged_event(:idv_socure_kyc_results)
      stored_and_logged = [result.to_h, analytics.events].to_json
      expect(stored_and_logged).to_not match(
        /900-66-9999|1970-01-02|Matchedfirst|99 Previous Rd|2025550199|bestMatchedEntity/,
      )
    end

    it 'cannot read what Socure knows about the matched person' do
      response = Proofing::Socure::Riskos::Responses::KycResponse.new(
        evaluation: Proofing::Socure::Riskos::Evaluation.new(evaluation),
        check: Proofing::Socure::Riskos::Enrichment.new(check),
      )

      expect(kyc_plus['bestMatchedEntity']).to be_present
      expect(response.send(:kyc, 'bestMatchedEntity')).to be_nil
    end
  end

  context 'when the workflow runs Verify' do
    before do
      check['request']['modules'] = ['kyc']
      check['response']['kyc'] = check['response'].delete('kycPlus').except('bestMatchedEntity')
    end

    it_behaves_like 'a passing identity check'
  end

  it 'logs that RiskOS handled the check, and its decision' do
    result

    expect(analytics).to have_logged_event(
      :idv_socure_kyc_results,
      hash_including(
        success: true,
        vendor_name: 'socure_kyc',
        socure_api: 'riskos',
        socure_riskos: {
          eval_id: '00000003-0000-4000-8000-000000000000',
          workflow: 'kyc',
          workflow_version: '2.4.0',
          decision: 'ACCEPT',
          tags: ['Accept'],
        },
      ),
    )
  end

  context 'when RiskOS decides ACCEPT but our rules do not pass the person' do
    it 'fails an SSN that does not match, and allows AAMVA to rescue it as today' do
      kyc_plus['fieldValidations']['ssn'] = 0.01

      expect(result.to_h[:socure_riskos][:decision]).to eq('ACCEPT')
      expect(result).to have_attributes(
        success: false,
        exception: nil,
        failed_result_can_pass_with_additional_verification: true,
        attributes_requiring_additional_verification: [:ssn],
      )
    end

    context 'with an automatic failure reason code' do
      before do
        allow(IdentityConfig.store).to receive(:idv_socure_kyc_auto_failure_reason_codes)
          .and_return(['R907'])
        kyc_plus['reasonCodes'] = ['R907']
      end

      it 'fails and cannot be rescued' do
        expect(result).to have_attributes(
          success: false,
          failed_result_can_pass_with_additional_verification: false,
        )
      end

      context 'when an SSA proofing agent bypasses the reason code' do
        let(:is_proofing_agent) { true }

        it 'passes, like the legacy proofer' do
          allow(IdentityConfig.store).to receive(:ssa_proofing_agent_socure_kyc_bypass_reason_codes)
            .and_return(['R907'])

          expect(result.success?).to eq(true)
          expect(result.to_h[:bypassed_reason_codes].to_a).to eq(['R907'])
        end
      end
    end
  end

  context 'when the check failed but RiskOS still decided ACCEPT' do
    before do
      check.merge!(
        'status_code' => 400,
        'response' => {
          'response' => { referenceId: 'failed-reference-id', msg: 'Invalid name.' }.to_json,
        },
      )
    end

    it 'returns an exception result' do
      expect(result).to have_attributes(
        success: false,
        vendor_name: 'socure_kyc',
        transaction_id: 'failed-reference-id',
        exception: an_instance_of(Proofing::Socure::Riskos::CheckFailedError),
      )
      expect(result.exception.message).to eq('Invalid name. (400)')
      expect(result.to_h).to include(
        socure_api: 'riskos',
        socure_riskos: hash_including(decision: 'ACCEPT'),
      )
    end
  end

  context 'when the check has no identity section' do
    before { check['response'].delete('kycPlus') }

    it 'returns an exception result' do
      expect(result.success?).to eq(false)
      expect(result.exception.message).to eq('No kyc or kycPlus section on response')
    end
  end

  context 'when RiskOS times out' do
    before { stub_request(:post, evaluation_url).to_timeout }

    it 'returns a timed out result' do
      expect(result.success?).to eq(false)
      expect(result.timed_out?).to eq(true)
      expect(result.to_h[:socure_api]).to eq('riskos')
    end
  end
end
