require 'rails_helper'

RSpec.describe Proofing::Socure::Riskos::ShadowMode do
  let(:user) { create(:user) }
  let(:applicant_pii) { Idp::Constants::MOCK_IDV_APPLICANT_WITH_SSN }
  let(:real_result) { { success: true, vendor_name: 'socure_kyc', socure_api: 'legacy' } }
  let(:product) { :kyc }
  let(:riskos_enabled) { true }
  let(:kyc_shadow_percent) { 100 }
  let(:phone_risk_shadow_percent) { 0 }
  let(:other_vendors) { false }

  subject(:compare_later) do
    described_class.compare_later(
      product:,
      step: 'verify_info',
      user:,
      applicant_pii:,
      real_result:,
      passed: true,
      service_provider_issuer: 'sp-issuer',
    )
  end

  before do
    ActiveJob::Base.queue_adapter = :test
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_enabled: riskos_enabled,
      socure_riskos_kyc_shadow_percent: kyc_shadow_percent,
      socure_riskos_phone_risk_shadow_percent: phone_risk_shadow_percent,
      socure_riskos_shadow_other_vendors: other_vendors,
    )
    reload_ab_tests
  end

  after { reload_ab_tests_with_real_config }

  def enqueued_job
    ActiveJob::Base.queue_adapter.enqueued_jobs.sole
  end

  it 'starts a job with what the real check was sent and what it returned' do
    expect { compare_later }.to have_enqueued_job(SocureRiskosShadowJob)
      .on_queue('intentionally_delayed').with(
        product: 'kyc',
        step: 'verify_info',
        encrypted_arguments: kind_of(String),
        service_provider_issuer: 'sp-issuer',
        user_uuid: user.uuid,
      )

    arguments = JSON.parse(
      Encryption::Encryptors::BackgroundProofingArgEncryptor.new.decrypt(
        enqueued_job[:args].first['encrypted_arguments'],
      ),
      symbolize_names: true,
    )
    expected = JSON.parse({ applicant_pii:, real_result:, passed: true }.to_json)
    expect(arguments).to eq(expected.deep_symbolize_keys)
  end

  it 'encrypts everything about the person' do
    compare_later

    expect(enqueued_job.to_json).to_not match(
      /#{applicant_pii[:first_name]}|#{applicant_pii[:ssn]}|#{applicant_pii[:dob]}/i,
    )
  end

  shared_examples 'a check that is not compared' do
    it 'does not start a job' do
      expect { compare_later }.to_not have_enqueued_job(SocureRiskosShadowJob)
    end
  end

  context 'when RiskOS is disabled' do
    let(:riskos_enabled) { false }

    it_behaves_like 'a check that is not compared'
  end

  context 'when the user is not in the percentage' do
    let(:kyc_shadow_percent) { 0 }

    it_behaves_like 'a check that is not compared'
  end

  context 'when only the other product has a percentage' do
    let(:kyc_shadow_percent) { 0 }
    let(:phone_risk_shadow_percent) { 100 }

    it_behaves_like 'a check that is not compared'

    it 'compares the other product' do
      expect do
        described_class.compare_later(
          product: :phone_risk,
          step: 'phone',
          user:,
          applicant_pii:,
          real_result: real_result.merge(vendor_name: 'socure_phonerisk'),
          passed: true,
          service_provider_issuer: nil,
        )
      end.to have_enqueued_job(SocureRiskosShadowJob).with(hash_including(product: 'phone_risk'))
    end
  end

  context 'when the user is proofing in person' do
    before { create(:in_person_enrollment, :pending, user:) }

    it_behaves_like 'a check that is not compared'
  end

  context 'when the real check already used RiskOS' do
    let(:other_vendors) { true }
    let(:real_result) { { success: true, socure_api: 'riskos' } }

    it_behaves_like 'a check that is not compared'

    context 'before it failed over to another vendor' do
      let(:real_result) do
        {
          success: true,
          vendor_name: 'lexisnexis:instant_verify',
          attempts: {
            socure_kyc: { success: false, socure_api: 'riskos' },
            instant_verify: { success: true },
          },
        }
      end

      it_behaves_like 'a check that is not compared'
    end

    context 'before a second phone vendor' do
      let(:real_result) do
        {
          success: true,
          vendor_name: 'lexisnexis:phone_finder_ddp',
          alternate_result: { success: false, socure_api: 'riskos' },
        }
      end

      it_behaves_like 'a check that is not compared'
    end
  end

  context 'when Socure did not check the user' do
    let(:real_result) { { success: true, vendor_name: 'lexisnexis:instant_verify' } }

    it_behaves_like 'a check that is not compared'

    context 'with other vendors included' do
      let(:other_vendors) { true }

      it 'starts a job' do
        expect { compare_later }.to have_enqueued_job(SocureRiskosShadowJob)
      end
    end
  end

  context 'when legacy Socure checked the user before another vendor did' do
    let(:real_result) do
      {
        success: true,
        vendor_name: 'lexisnexis:phone_finder_ddp',
        alternate_result: { success: false, socure_api: 'legacy' },
      }
    end

    it 'starts a job, since Socure already has their details' do
      expect { compare_later }.to have_enqueued_job(SocureRiskosShadowJob)
    end
  end

  it 'reports an error without raising it, since the real check has already finished' do
    allow(SocureRiskosShadowJob).to receive(:perform_later).and_raise('no database')
    expect(NewRelic::Agent).to receive(:notice_error).with(an_instance_of(RuntimeError))

    expect { compare_later }.to_not raise_error
  end

  context 'when both products are at the same partial percentage' do
    let(:kyc_shadow_percent) { 20 }
    let(:phone_risk_shadow_percent) { 20 }
    let(:users) { Array.new(1_000) { build_stubbed(:user, uuid: SecureRandom.uuid) } }

    def sampled(test_name)
      users.select do |user|
        AbTests.all[test_name].bucket(
          request: nil, service_provider: nil, session: nil, user_session: nil, user:,
        ) == :shadow
      end
    end

    it 'compares the same people for both' do
      expect(sampled(:SOCURE_RISKOS_SHADOW_KYC).size).to be_within(60).of(200)
      expect(sampled(:SOCURE_RISKOS_SHADOW_KYC)).to eq(sampled(:SOCURE_RISKOS_SHADOW_PHONE_RISK))
    end

    it 'does not favor the users who move to RiskOS first' do
      allow(IdentityConfig.store).to receive(:socure_riskos_kyc_percent).and_return(20)
      reload_ab_tests

      already_on_riskos = sampled(:SOCURE_RISKOS_SHADOW_KYC).count do |user|
        Proofing::Socure::ApiSelector.riskos?(product: :kyc, user_uuid: user.uuid)
      end

      # About 20% of 200, instead of all of them.
      expect(already_on_riskos).to be_within(30).of(40)
    end
  end
end
