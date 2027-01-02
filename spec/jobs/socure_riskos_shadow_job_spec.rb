require 'rails_helper'

RSpec.describe SocureRiskosShadowJob do
  let(:user) { create(:user) }
  let(:analytics) { FakeAnalytics.new(user:) }
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:evaluation) { SocureRiskosFixtures.evaluation(fixture) }
  let(:check) { evaluation['data_enrichments'][0]['response'] }
  let(:product) { 'kyc' }
  let(:fixture) { :kyc_plus }
  let(:applicant_pii) { Idp::Constants::MOCK_IDV_APPLICANT_WITH_SSN }
  let(:passed) { true }
  let(:real_result) do
    Proofing::Resolution::Result.new(
      success: passed,
      vendor_name: 'socure_kyc',
      transaction_id: 'real-transaction-id',
      reason_codes: { I919: 'Resolved' },
      verified_attributes: %i[first_name last_name address dob ssn],
      socure_api: 'legacy',
    ).to_h
  end
  let(:arguments) do
    {
      product:,
      step: 'verify_info',
      encrypted_arguments: Encryption::Encryptors::BackgroundProofingArgEncryptor.new.encrypt(
        { applicant_pii:, real_result:, passed: }.to_json,
      ),
      service_provider_issuer: 'sp-issuer',
      user_uuid: user.uuid,
    }
  end

  before do
    allow(Analytics).to receive(:new).and_return(analytics)
    stub_request(:post, evaluation_url).to_return do
      {
        status: 200,
        body: evaluation.to_json,
        headers: { 'Content-Type' => 'application/json' },
      }
    end
  end

  subject(:perform) { described_class.perform_now(**arguments) }

  def logged_result
    analytics.events[:idv_socure_riskos_shadow_result].sole
  end

  describe 'comparing an identity check' do
    it 'logs both results' do
      perform

      expect(Analytics).to have_received(:new)
        .with(user:, request: nil, session: {}, sp: 'sp-issuer')
      expect(logged_result).to match(
        product: 'kyc',
        step: 'verify_info',
        agreement: 'both_passed',
        real_result: {
          passed: true,
          success: true,
          timed_out: false,
          vendor_name: 'socure_kyc',
          transaction_id: 'real-transaction-id',
          reason_codes: { I919: 'Resolved' },
          verified_attributes: %w[first_name last_name address dob ssn],
          attributes_requiring_additional_verification: [],
          socure_api: 'legacy',
        },
        riskos_result: hash_including(
          passed: true,
          success: true,
          timed_out: false,
          vendor_name: 'socure_kyc',
          verified_attributes: Set[:first_name, :last_name, :address, :phone, :dob, :ssn],
          socure_api: 'riskos',
          socure_riskos: hash_including(
            workflow: 'kyc',
            eval_id: evaluation['eval_id'],
          ),
        ),
        vendor_request_time_in_ms: kind_of(Float),
      )
    end

    it 'sends RiskOS what the real check was sent' do
      perform

      input = Proofing::Socure::IdPlus::Input.new(
        applicant_pii.slice(*Proofing::Socure::IdPlus::Input.members),
      )
      expected = Proofing::Socure::Riskos::Requests::KycRequest.new(
        config: Proofing::Socure::Riskos::Config.new(
          user_uuid: user.uuid, user_email: user.last_sign_in_email_address.email,
        ),
        input:,
      ).individual
      expect(WebMock).to(
        have_requested(:post, evaluation_url).once.with do |request|
          individual = JSON.parse(request.body, symbolize_names: true).dig(:data, :individual)
          expect(individual).to eq(expected)
          expect(individual[:national_id]).to eq(applicant_pii[:ssn])
        end,
      )
    end

    it 'does not count as a real check' do
      expect { perform }.to_not change { SpCost.count }
      expect(analytics).to_not have_logged_event(:idv_socure_kyc_results)
    end

    it 'does not log anything about the person that either API returned' do
      check['kycPlus']['bestMatchedEntity'] = { 'firstName' => 'Zelda', 'ssn' => '123456789' }

      perform

      expect(analytics.events.to_json).to_not match(/Zelda|123456789|bestMatchedEntity/)
    end

    context 'when RiskOS could not match a field' do
      before { check['kycPlus']['fieldValidations']['streetAddress'] = 0.01 }

      it 'reports the disagreement and which field it was' do
        perform

        expect(logged_result).to include(
          agreement: 'only_real_check_passed',
          riskos_result: hash_including(
            passed: false,
            success: false,
            attributes_requiring_additional_verification: [:address],
          ),
        )
      end

      context 'and the state ID check covers that field' do
        let(:applicant_pii) do
          super().merge(aamva_verified_attributes: %w[address], address_edited: false)
        end

        before do
          allow(IdentityConfig.store).to receive(:idv_aamva_get_to_yes_enabled_vendors)
            .and_return(['socure_kyc'])
        end

        it 'counts as passed, because the user would have passed' do
          perform

          expect(logged_result).to include(
            agreement: 'both_passed',
            riskos_result: hash_including(passed: true, success: false),
          )
        end
      end
    end

    context 'when the real check failed' do
      let(:passed) { false }

      it 'reports that only RiskOS passed the user' do
        perform

        expect(logged_result[:agreement]).to eq('only_riskos_passed')
      end

      it 'agrees when RiskOS also fails the user' do
        check['kycPlus']['fieldValidations']['ssn'] = 0.01

        perform

        expect(logged_result[:agreement]).to eq('both_failed')
      end
    end

    context 'when another vendor made the real check' do
      let(:real_result) do
        Proofing::Resolution::Result.new(
          success: true,
          vendor_name: 'lexisnexis:instant_verify',
          errors: { 'Execute Instant Verify': [{ 'Items' => ['details'] }] },
          transaction_id: 'ln-transaction-id',
        ).to_h
      end

      it 'logs which vendor it was' do
        perform

        expect(logged_result).to include(
          agreement: 'both_passed',
          real_result: hash_including(vendor_name: 'lexisnexis:instant_verify'),
        )
        expect(logged_result[:real_result]).to_not include(:errors, :socure_api)
      end
    end
  end

  describe 'comparing a phone check' do
    let(:product) { 'phone_risk' }
    let(:fixture) { :phone_risk }
    let(:applicant_pii) { Idp::Constants::MOCK_IDV_APPLICANT_WITH_PHONE }
    let(:real_result) do
      Proofing::AddressResult.new(
        success: true,
        vendor_name: 'socure_phonerisk',
        phone_verified: true,
        transaction_id: 'real-transaction-id',
        socure_api: 'legacy',
        result: {
          phonerisk: { score: 0.01, reason_codes: { I123: 'Low' }, signals: { phone: { a: 1 } } },
          name_phone_correlation: { score: 0.99, reason_codes: {} },
          customer_user_id: user.uuid,
        },
      ).to_h
    end

    it 'logs the scores from both, without the signals about the phone' do
      perform

      expect(logged_result).to include(
        product: 'phone_risk',
        agreement: 'both_passed',
        real_result: hash_including(
          phonerisk: { score: 0.01, reason_codes: { I123: 'Low' } },
          name_phone_correlation: { score: 0.99, reason_codes: {} },
        ),
        riskos_result: hash_including(
          phonerisk: { score: check['phoneRisk']['score'], reason_codes: kind_of(Hash) },
          name_phone_correlation: {
            score: check['namePhoneCorrelation']['score'], reason_codes: kind_of(Hash)
          },
        ),
      )
      expect(logged_result.to_json).to_not include('signals')
    end

    it 'does not send an email address, because the real check does not have one' do
      perform

      expect(WebMock).to(
        have_requested(:post, evaluation_url).with do |request|
          expect(JSON.parse(request.body).dig('data', 'individual')).to_not have_key('email')
        end,
      )
    end

    context 'when LexisNexis made the real check' do
      let(:real_result) do
        Proofing::AddressResult.new(
          success: false,
          vendor_name: 'lexisnexis:phone_finder_ddp',
          phone_verified: false,
          result: { phone_finder: { phone: '+12025550123' } },
        ).to_h
      end
      let(:passed) { false }

      it 'leaves out details that only LexisNexis has' do
        perform

        expect(logged_result).to include(
          agreement: 'only_riskos_passed',
          real_result: {
            passed: false,
            success: false,
            timed_out: false,
            vendor_name: 'lexisnexis:phone_finder_ddp',
            transaction_id: '',
          },
        )
      end
    end

    context 'when RiskOS returns a response we cannot read' do
      before { check.delete('phoneRisk') }

      it 'logs the error without failing, since a failed job sets off an alarm' do
        expect(NewRelic::Agent).to receive(:notice_error).with(an_instance_of(RuntimeError))

        expect { perform }.to_not raise_error
        expect(logged_result).to include(
          agreement: 'not_compared',
          riskos_result: hash_including(
            exception: have_attributes(message: 'No phonerisk section on response'),
          ),
        )
      end
    end
  end

  describe 'errors' do
    it 'does not count a timeout as a disagreement' do
      stub_request(:post, evaluation_url).to_timeout

      expect { perform }.to_not raise_error
      expect(logged_result).to include(
        agreement: 'not_compared',
        riskos_result: hash_including(timed_out: true),
      )
    end

    it 'does not try again, because that would start another evaluation' do
      stub_request(:post, evaluation_url).to_return(status: 503)

      perform

      expect(WebMock).to have_requested(:post, evaluation_url).once
      expect(logged_result[:agreement]).to eq('not_compared')
    end

    context 'when the real check had an error' do
      let(:passed) { false }
      let(:real_result) do
        Proofing::Resolution::Result.new(
          success: false,
          vendor_name: 'socure_kyc',
          exception: Proofing::TimeoutError.new('Timed out'),
          socure_api: 'legacy',
        ).to_h
      end

      it 'does not count it as a disagreement either' do
        perform

        expect(logged_result).to include(
          agreement: 'not_compared',
          real_result: hash_including(timed_out: true, exception: 'Timed out'),
        )
      end
    end

    it 'does nothing when the user has been deleted' do
      arguments
      user.destroy!

      perform

      expect(WebMock).to_not have_requested(:post, evaluation_url)
      expect(analytics.events).to be_empty
    end

    it 'drops a job that waited too long' do
      job = described_class.new(**arguments)
      job.enqueued_at = 10.minutes.ago

      expect { job.perform_now }.to_not raise_error
      expect(WebMock).to_not have_requested(:post, evaluation_url)
    end
  end

  describe 'the limit on waiting and running jobs' do
    let(:max_jobs) { 2 }

    before do
      allow(IdentityConfig.store).to receive(:socure_riskos_shadow_max_jobs).and_return(max_jobs)
      # The limit only applies to the queue we use in production.
      ActiveJob::Base.queue_adapter = :good_job
      GoodJob::Job.delete_all
    end

    after { GoodJob::Job.delete_all }

    it 'skips new jobs once it is reached, and starts them again when there is room' do
      results = Array.new(4) { described_class.perform_later(**arguments) }

      expect(results.map(&:present?)).to eq([true, true, false, false])
      expect(GoodJob::Job.count).to eq(2)

      GoodJob.perform_inline
      expect(analytics.events[:idv_socure_riskos_shadow_result].count).to eq(2)
      expect(described_class.perform_later(**arguments)).to be_present
    end

    it 'lets real checks go first, even if they started later' do
      order = []
      allow_any_instance_of(described_class).to receive(:perform) { order << :shadow }
      allow_any_instance_of(ResolutionProofingJob).to receive(:perform) { order << :real }

      described_class.perform_later(**arguments)
      ResolutionProofingJob.perform_later
      GoodJob.perform_inline

      expect(order).to eq(%i[real shadow])
    end

    it 'drops waiting jobs if the limit is lowered, instead of keeping them in the queue' do
      described_class.perform_later(**arguments)
      allow(IdentityConfig.store).to receive(:socure_riskos_shadow_max_jobs).and_return(0)

      GoodJob.perform_inline

      expect(GoodJob::Job.count).to eq(0)
      expect(WebMock).to_not have_requested(:post, evaluation_url)
    end
  end
end
