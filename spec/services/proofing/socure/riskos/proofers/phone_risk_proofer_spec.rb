require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::Proofers::PhoneRiskProofer do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:evaluation) { SocureRiskosFixtures.evaluation(:phone_risk) }
  let(:check) { evaluation['data_enrichments'][0]['response'] }
  let(:bypasses_enabled) { false }

  subject(:result) do
    described_class.new(
      Proofing::Socure::Riskos::Config.new(user_uuid: 'user-uuid', bypasses_enabled:),
    ).proof(first_name: 'Jane', last_name: 'Sample', phone: '2025550147')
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

  it 'returns the same kind of result as the legacy proofer' do
    expect(result).to have_attributes(
      success: true,
      exception: nil,
      errors: {},
      vendor_name: 'socure_phonerisk',
      transaction_id: '00000005-0000-4000-8000-000000000000',
      reference: '00000005-0000-4000-8000-000000000000',
      phone_verified: true,
    )
    expect(result.result).to include(
      :phonerisk,
      :name_phone_correlation,
      customer_user_id: 'custom-user-1',
      phonerisk_successful: true,
      name_correlation_successful: true,
    )
  end

  it 'logs that RiskOS handled the check, and its decision' do
    expect(result.to_h[:socure_api]).to eq('riskos')
    expect(result.to_h[:socure_riskos]).to eq(
      eval_id: '00000003-0000-4000-8000-000000000000',
      workflow: 'phone_risk',
      workflow_version: '2.7.0',
      decision: 'ACCEPT',
      tags: ['Accept'],
    )
  end

  context 'when RiskOS decides ACCEPT but our rules do not pass the phone' do
    it 'fails a high phone risk score' do
      check['phoneRisk']['score'] = 0.99

      expect(result.to_h[:socure_riskos][:decision]).to eq('ACCEPT')
      expect(result.success?).to eq(false)
      expect(result.exception).to be_nil
    end

    it 'fails a low name correlation score' do
      check['namePhoneCorrelation']['score'] = 0.01

      expect(result.success?).to eq(false)
    end

    it 'fails an automatic failure reason code' do
      allow(IdentityConfig.store).to receive(:idv_socure_phonerisk_auto_failure_reason_codes)
        .and_return(['R616'])
      check['phoneRisk']['reasonCodes'] = ['R616']

      expect(result.success?).to eq(false)
      expect(result.phone_verified).to eq(true)
    end
  end

  context 'when the user is proofing with an agent and the reason code is bypassed' do
    let(:bypasses_enabled) { true }

    it 'passes, like the legacy proofer' do
      allow(IdentityConfig.store).to receive_messages(
        idv_socure_phonerisk_auto_failure_reason_codes: ['R616'],
        idv_proofing_agent_socure_phonerisk_bypassed_reason_codes: ['R616'],
      )
      check['phoneRisk']['reasonCodes'] = ['R616']

      expect(result.success?).to eq(true)
    end
  end

  context 'when the check failed but RiskOS still decided ACCEPT' do
    let(:evaluation) { SocureRiskosFixtures.evaluation(:phone_risk_check_failed) }

    it 'returns an exception result' do
      expect(NewRelic::Agent).to receive(:notice_error).with(Proofing::Socure::Riskos::CheckFailedError)
      expect(result).to have_attributes(
        success: false,
        phone_verified: false,
        vendor_name: 'socure_phonerisk',
        transaction_id: 'failed-reference-id',
        exception: an_instance_of(Proofing::Socure::Riskos::CheckFailedError),
      )
      expect(result.to_h).to include(
        socure_api: 'riskos',
        socure_riskos: hash_including(decision: 'ACCEPT', tags: ['Phone Risk Error', 'Accept']),
      )
    end
  end

  context 'when RiskOS is unavailable' do
    before { stub_request(:post, evaluation_url).to_return(status: 503) }

    it 'returns an exception result without evaluation details' do
      expect(result).to have_attributes(
        success: false,
        transaction_id: nil,
        exception: an_instance_of(Proofing::Socure::Riskos::RequestError),
      )
      expect(result.to_h[:socure_api]).to eq('riskos')
      expect(result.to_h).to_not include(:socure_riskos)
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
