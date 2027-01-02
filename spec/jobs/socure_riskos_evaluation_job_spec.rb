require 'rails_helper'

RSpec.describe SocureRiskosEvaluationJob do
  let(:evaluation) { SocureRiskosFixtures.evaluation(:docv_completed) }
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation/eval-id' }
  let(:link) { 'https://verify.socure.test/used' }
  let(:document_capture_session) do
    create(
      :document_capture_session,
      socure_riskos_eval_id: 'eval-id',
      socure_docv_capture_app_url: link,
    )
  end

  def perform(**)
    described_class.new.perform(
      document_capture_session_uuid: document_capture_session.uuid,
      eval_id: 'eval-id',
      **,
    )
  end

  # What SocureDocvResultsJob does in the end
  def store_result
    document_capture_session.reload.store_result_from_response(
      DocAuth::Response.new(success: true), attempt: 1
    )
  end

  def attempts
    RateLimiter.new(user: document_capture_session.user, rate_limit_type: :idv_doc_auth).attempts
  end

  def stored_link
    document_capture_session.reload.socure_docv_capture_app_url
  end

  before do
    ActiveJob::Base.queue_adapter = :test
    allow(SocureDocvResultsJob).to receive(:perform_now)
    stub_request(:get, evaluation_url).to_return do
      {
        status: 200,
        body: evaluation.to_json,
        headers: { 'Content-Type' => 'application/json' },
      }
    end
  end

  context 'when the user completed the capture' do
    it 'counts an attempt, gets the result of that evaluation and clears the used link' do
      expect { perform }.to change { attempts }.from(0).to(1)
      expect(SocureDocvResultsJob).to have_received(:perform_now).once.with(
        document_capture_session_uuid: document_capture_session.uuid,
        async: true,
        riskos_eval_id: 'eval-id',
        riskos_evaluation: an_instance_of(Proofing::Socure::Riskos::Evaluation),
      )
      expect(stored_link).to be_nil
    end

    it 'keeps the link until the result is stored, so that no other capture can start first' do
      link_while_getting_result = nil
      allow(SocureDocvResultsJob).to receive(:perform_now) do
        link_while_getting_result = stored_link
      end

      perform

      expect(link_while_getting_result).to eq(link)
    end

    it 'does nothing when it runs again for an evaluation it already handled' do
      allow(SocureDocvResultsJob).to receive(:perform_now) { store_result }
      2.times { perform }

      expect(attempts).to eq(1)
      expect(SocureDocvResultsJob).to have_received(:perform_now).once
    end

    it 'keeps the link to a capture that started while this one was being handled' do
      allow(SocureDocvResultsJob).to receive(:perform_now) do
        DocumentCaptureSession.find(document_capture_session.id).update!(
          socure_riskos_eval_id: 'newer-eval-id',
          socure_docv_capture_app_url: 'https://verify.socure.test/newer',
        )
      end

      perform

      expect(stored_link).to eq('https://verify.socure.test/newer')
    end

    it 'counts one attempt if it runs again because getting the result failed' do
      allow(SocureDocvResultsJob).to receive(:perform_now).and_raise('failed')
      expect { perform }.to raise_error('failed')
      expect(stored_link).to eq(link)

      allow(SocureDocvResultsJob).to receive(:perform_now)
      perform

      expect(attempts).to eq(1)
      expect(SocureDocvResultsJob).to have_received(:perform_now).twice
      expect(stored_link).to be_nil
    end

    it 'stores the result of the evaluation it got, without asking RiskOS for it again' do
      document_capture_session.update!(
        document_type_requested: Idp::Constants::DocumentTypes::STATE_ID_CARD,
      )
      allow(SocureDocvResultsJob).to receive(:perform_now).and_call_original
      stub_request(:get, evaluation_url)
        .to_return(
          status: 200,
          body: evaluation.to_json,
          headers: { 'Content-Type' => 'application/json' },
        )
        .then.to_timeout

      perform

      expect(document_capture_session.reload.load_result).to have_attributes(success: true)
      expect(WebMock).to have_requested(:get, evaluation_url).once
    end
  end

  shared_examples 'a capture without an attempt or a result' do
    it 'does not count an attempt or get a result' do
      perform

      expect(attempts).to eq(0)
      expect(SocureDocvResultsJob).to_not have_received(:perform_now)
    end
  end

  context 'when the link expired' do
    before do
      evaluation['data_enrichments'][0]['response']['status'] = 'SESSION_EXPIRED'
    end

    it_behaves_like 'a capture without an attempt or a result'

    it 'clears the link, so that a retry gets a new one' do
      perform

      expect(stored_link).to be_nil
    end
  end

  context 'when the user declined consent' do
    before do
      evaluation['data_enrichments'][0]['response']['status'] = 'CONSENT_DECLINED'
    end

    it_behaves_like 'a capture without an attempt or a result'

    it 'clears the link, so that a retry gets a new one' do
      perform

      expect(stored_link).to be_nil
    end
  end

  context 'when the user has not finished' do
    let(:evaluation) { SocureRiskosFixtures.evaluation(:docv_paused) }

    it_behaves_like 'a capture without an attempt or a result'

    it 'keeps the link, which still works' do
      perform

      expect(stored_link).to eq(link)
    end
  end

  context 'when RiskOS is still running' do
    before { evaluation['eval_status'] = 'evaluation_in_process' }

    it_behaves_like 'a capture without an attempt or a result'

    it 'clears the link when the wait page gives up, so that a retry gets a new one' do
      perform(async: false)

      expect(stored_link).to be_nil
    end

    it 'gets the result once the webhook says that RiskOS is done' do
      perform(async: false)
      expect(SocureDocvResultsJob).to_not have_received(:perform_now)

      evaluation['eval_status'] = 'evaluation_completed'
      perform

      expect(attempts).to eq(1)
      expect(SocureDocvResultsJob).to have_received(:perform_now).once
    end
  end

  context 'when the user has started another capture since' do
    before { document_capture_session.update!(socure_riskos_eval_id: 'newer-eval-id') }

    it_behaves_like 'a capture without an attempt or a result'

    it 'keeps the link to the new capture' do
      perform

      expect(stored_link).to eq(link)
      expect(WebMock).to_not have_requested(:get, evaluation_url)
    end
  end

  context 'when RiskOS is unavailable' do
    before { stub_request(:get, evaluation_url).to_timeout }

    it_behaves_like 'a capture without an attempt or a result'

    it 'reports the error without raising it, since the wait page also runs this' do
      allow(NewRelic::Agent).to receive(:notice_error)

      expect { perform }.to_not raise_error
      expect(NewRelic::Agent).to have_received(:notice_error).with(Proofing::TimeoutError)
      expect(stored_link).to eq(link)
    end

    it 'clears the link when the wait page gives up, so that a retry gets a new one' do
      perform(async: false)

      expect(stored_link).to be_nil
    end

    it 'gets the result if the webhook comes after the wait page gave up' do
      perform(async: false)
      stub_request(:get, evaluation_url).to_return(
        status: 200,
        body: evaluation.to_json,
        headers: { 'Content-Type' => 'application/json' },
      )
      perform

      expect(attempts).to eq(1)
      expect(SocureDocvResultsJob).to have_received(:perform_now).once
    end

    it 'keeps the link to a newer capture when the wait page gives up' do
      stub_request(:get, evaluation_url).to_return do
        DocumentCaptureSession.find(document_capture_session.id).update!(
          socure_riskos_eval_id: 'newer-eval-id',
          socure_docv_capture_app_url: 'https://verify.socure.test/newer',
        )
        raise Faraday::TimeoutError
      end

      perform(async: false)

      expect(stored_link).to eq('https://verify.socure.test/newer')
    end
  end

  describe 'running again when RiskOS cannot answer', :freeze_time do
    let(:arguments) do
      { document_capture_session_uuid: document_capture_session.uuid, eval_id: 'eval-id' }
    end

    before do
      stub_const(
        'Proofing::Socure::Riskos::Client::RETRY_OPTIONS',
        Proofing::Socure::Riskos::Client::RETRY_OPTIONS.merge(interval: 0),
      )
    end

    # @return [Array<Float>] seconds that the job waits before each time it runs again
    def waits_until_done(**)
      waits = []
      described_class.perform_now(**arguments, **)
      while (job = ActiveJob::Base.queue_adapter.enqueued_jobs.pop)
        waits << (job['scheduled_at'].to_time - Time.zone.now)
        ActiveJob::Base.execute(job)
      end
      waits
    end

    it 'waits longer each time, then stops' do
      stub_request(:get, evaluation_url).to_return(status: 503)

      expect(waits_until_done).to match(
        [be_between(5, 7.5), be_between(15, 22.5), be_between(45, 67.5)],
      )
      expect(attempts).to eq(0)
      expect(stored_link).to eq(link)
    end

    it 'waits as long as RiskOS asks when it limits our requests' do
      stub_request(:get, evaluation_url)
        .to_return({ status: 429, headers: { 'X-Retry-After' => '20' } })
        .to_return(
          status: 200,
          body: evaluation.to_json,
          headers: { 'Content-Type' => 'application/json' },
        )

      expect(waits_until_done).to match([be_between(20, 30)])
      expect(attempts).to eq(1)
      expect(SocureDocvResultsJob).to have_received(:perform_now).once
      expect(stored_link).to be_nil
    end

    it 'does not wait as long as RiskOS asks once we reach the daily limit' do
      stub_request(:get, evaluation_url)
        .to_return(status: 429, headers: { 'X-Retry-After' => '3600' })

      expect(waits_until_done).to all(be_between(60, 90)).and have_attributes(size: 3)
    end

    it 'runs again after a timeout' do
      stub_request(:get, evaluation_url).to_timeout

      expect(waits_until_done.size).to eq(3)
    end

    [408, 409, 423].each do |status|
      it "runs again when RiskOS answers with #{status}" do
        stub_request(:get, evaluation_url).to_return(status:)

        expect(waits_until_done.size).to eq(3)
      end
    end

    it 'does not run again when RiskOS rejects the request' do
      stub_request(:get, evaluation_url).to_return(status: 400)

      expect(waits_until_done).to be_empty
    end

    it 'does not retry at all when a user is waiting' do
      stub_request(:get, evaluation_url).to_return(status: 503)

      expect(waits_until_done(async: false)).to be_empty
      expect(WebMock).to have_requested(:get, evaluation_url).once
    end

    it 'can get the evaluation and its result before our own page limit' do
      expect(2 * IdentityConfig.store.socure_riskos_fetch_timeout_in_seconds)
        .to be < IdentityConfig.store.rack_timeout_service_timeout_seconds
    end
  end

  context 'when the document capture session no longer exists' do
    it 'does nothing' do
      expect do
        described_class.new.perform(document_capture_session_uuid: 'missing', eval_id: 'eval-id')
      end.to_not raise_error
      expect(SocureDocvResultsJob).to_not have_received(:perform_now)
    end
  end
end
