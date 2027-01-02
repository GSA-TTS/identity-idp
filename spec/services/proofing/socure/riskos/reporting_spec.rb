require 'rails_helper'
require 'event_summarizer/idv_matcher'
require 'reporting/sp_proofing_events_by_uuid'

# RiskOS results keep the legacy vendor names and result shapes, so reporting that reads them needs
# no changes. These examples run real RiskOS answers through each report. Webhooks are different:
# RiskOS sends the steps of a capture as notes, not as event types.
RSpec.describe 'Socure RiskOS results in reporting' do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:user_uuid) { SecureRandom.uuid }
  let(:service_provider) { create(:service_provider) }
  let(:matcher) { EventSummarizer::IdvMatcher.new }

  def stub_evaluation(evaluation, method: :post, url: evaluation_url)
    stub_request(method, url).to_return(
      status: 200,
      body: evaluation.to_json,
      headers: { 'Content-Type' => 'application/json' },
    )
  end

  # @return [Hash] an event as the summarizer reads it from CloudWatch
  def cloudwatch_event(name, properties)
    {
      '@timestamp' => Time.zone.now,
      'name' => name,
      '@message' => { 'properties' => { 'event_properties' => properties.as_json } },
    }
  end

  def summary_events
    matcher.current_idv_attempt.significant_events.map { |event| [event.type, event.description] }
  end

  before do
    allow(matcher).to receive(:current_idv_attempt).and_return(
      EventSummarizer::IdvMatcher::IdvAttempt.new(started_at: Time.zone.now),
    )
  end

  describe 'KYC' do
    let(:evaluation) { SocureRiskosFixtures.evaluation(:kyc_plus) }
    let(:kyc_plus) { evaluation['data_enrichments'][0]['response']['kycPlus'] }
    let(:plugin) do
      Proofing::Resolution::Plugins::StateIdAddressPlugin.new(
        proofer: Proofing::Socure::Riskos::Proofers::KycProofer.new(
          Proofing::Socure::Riskos::Config.new(user_uuid:, user_email: 'a@example.com'),
          FakeAnalytics.new,
        ),
        sp_cost_token: Proofing::Resolution::ProgressiveProofer::PROOFING_VENDOR_SP_COST_TOKENS
          .fetch(:socure_kyc),
      )
    end

    subject(:result) do
      plugin.call(
        applicant_pii: Idp::Constants::MOCK_IDV_APPLICANT_WITH_SSN,
        current_sp: service_provider,
        residential_address_resolution_result: Proofing::Resolution::Result.new(success: true),
        ipp_enrollment_in_progress: false,
        timer: JobHelpers::Timer.new,
      )
    end

    before do
      kyc_plus['fieldValidations']['ssn'] = 0.01
      kyc_plus['reasonCodes'] += ['R919']
      stub_evaluation(evaluation)
    end

    it 'logs the vendor, evaluation, decision, tags and reason codes' do
      expect(result.to_h).to include(
        success: false,
        vendor_name: 'socure_kyc',
        socure_api: 'riskos',
        socure_riskos: hash_including(
          eval_id: evaluation['eval_id'],
          decision: 'ACCEPT',
          tags: ['Accept'],
        ),
        reason_codes: hash_including('R919'),
      )
    end

    it 'records the partner cost as a Socure resolution with the RiskOS reference' do
      expect { result }.to change { SpCost.where(cost_type: 'socure_resolution').count }.by(1)
      expect(SpCost.last).to have_attributes(
        issuer: service_provider.issuer,
        transaction_id: result.transaction_id,
      )
      expect(result.transaction_id).to be_present
    end

    it 'is explained by the event summarizer as a Socure KYC failure' do
      matcher.handle_cloudwatch_event(
        cloudwatch_event(
          'IdV: doc auth verify proofing results',
          success: false,
          proofing_results: { context: { stages: { resolution: result.to_h } } },
        ),
      )

      expect(summary_events).to contain_exactly(
        [:socure_kyc_failures, a_string_matching(/\ASocure KYC request failed:.*R919: /m)],
      )
    end
  end

  describe 'Phone Risk' do
    let(:evaluation) { SocureRiskosFixtures.evaluation(:phone_risk) }

    subject(:result) do
      Proofing::AddressProofer.new(user_uuid:, user_email: 'a@example.com').proof(
        applicant_pii: { first_name: 'Jane', last_name: 'Sample', phone: '2025550147' },
        current_sp: service_provider,
      )
    end

    before do
      allow(IdentityConfig.store).to receive_messages(
        idv_address_primary_vendor: :socure,
        socure_riskos_enabled: true,
        socure_riskos_phone_risk_percent: 100,
      )
      reload_ab_tests
      evaluation['data_enrichments'][0]['response']['phoneRisk']['score'] = 0.99
      stub_evaluation(evaluation)
    end

    it 'logs the vendor, evaluation, decision and tags' do
      expect(result).to include(
        success: false,
        vendor_name: 'socure_phonerisk',
        socure_api: 'riskos',
        socure_riskos: hash_including(eval_id: evaluation['eval_id'], decision: 'ACCEPT'),
      )
      expect(result.dig(:result, :phonerisk, :reason_codes)).to be_present
    end

    it 'records the partner cost as a Socure address check with the RiskOS reference' do
      expect { result }.to change { SpCost.where(cost_type: 'socure_address').count }.by(1)
      expect(SpCost.last.transaction_id).to eq(result[:transaction_id]).and be_present
    end

    it 'is explained by the event summarizer as a Socure Phone Risk failure' do
      matcher.handle_cloudwatch_event(
        cloudwatch_event(
          'IdV: phone confirmation vendor',
          success: false,
          vendor: result.except(:errors, :success),
        ),
      )

      expect(summary_events).to contain_exactly(
        [
          :socure_phonerisk_failures,
          a_string_including('Socure Phone Risk request failed: Phone risk failed (score: 0.99)'),
        ],
      )
    end
  end

  describe 'document verification' do
    let(:evaluation) { SocureRiskosFixtures.evaluation(:docv_completed) }
    let(:analytics) { FakeAnalytics.new }
    let(:user) { create(:user) }
    let(:document_capture_session) do
      create(
        :document_capture_session,
        user:,
        requested_at: Time.zone.now,
        socure_riskos_eval_id: evaluation['eval_id'],
      )
    end

    def perform
      allow_any_instance_of(SocureDocvResultsJob).to receive(:analytics).and_return(analytics)
      SocureDocvResultsJob.perform_now(
        document_capture_session_uuid: document_capture_session.uuid,
        async: false,
        riskos_eval_id: evaluation['eval_id'],
      )
    end

    def logged_result
      analytics.events.fetch(:idv_socure_verification_data_requested).last
    end

    before do
      evaluation['data_enrichments'][1]['response']['documentVerification'].merge!(
        'decision' => { 'value' => 'reject' },
        'reasonCodes' => ['R819'],
      )
      stub_evaluation(evaluation, method: :get, url: "#{evaluation_url}/#{evaluation['eval_id']}")
      perform
    end

    it 'logs the vendor, evaluation, decision, tags and reason codes' do
      expect(logged_result).to include(
        success: false,
        vendor: 'Socure',
        socure_api: 'riskos',
        socure_riskos: hash_including(
          eval_id: evaluation['eval_id'],
          decision: 'ACCEPT',
          tags: [],
        ),
        reason_codes: ['R819'],
      )
    end

    it 'is explained by the event summarizer as a Socure DocV failure' do
      matcher.handle_cloudwatch_event(
        cloudwatch_event('idv_socure_verification_data_requested', logged_result),
      )

      expect(summary_events).to contain_exactly(
        [
          :socure_docv_failures,
          a_string_matching(/\ASocure DocV request failed.*R819: Document fails liveness check/m),
        ],
      )
    end
  end

  describe 'the steps of a capture in the partner report of proofing events' do
    it 'looks for the notes that RiskOS webhooks log' do
      query = Reporting::SpProofingEventsByUuid.new(
        issuers: [service_provider.issuer],
        agency_abbreviation: 'GSA',
        time_range: 1.day.ago..Time.zone.now,
      ).query(after_row: nil)
      notes = query.scan(/capture_progress = '([^']+)'/).flatten

      expect(notes).to eq(['Document Front Uploaded', 'Document Selfie Uploaded'])
      expect(SocureRiskosWebhookController::CAPTURE_PROGRESS_NOTES).to include(*notes)
    end
  end
end
