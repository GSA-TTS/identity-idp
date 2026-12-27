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

  def perform
    described_class.new.perform(
      document_capture_session_uuid: document_capture_session.uuid,
      eval_id: 'eval-id',
    )
  end

  def attempts
    RateLimiter.new(user: document_capture_session.user, rate_limit_type: :idv_doc_auth).attempts
  end

  def stored_link
    document_capture_session.reload.socure_docv_capture_app_url
  end

  before do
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
      expect(NewRelic::Agent).to receive(:notice_error).with(Proofing::TimeoutError)

      expect { perform }.to_not raise_error
      expect(stored_link).to eq(link)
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
