require 'rails_helper'

RSpec.describe SocureRiskosWebhookController do
  let(:token) { '11111111-1111-4111-8111-111111111111' }
  let(:authorization) { "Bearer #{token}" }
  let(:eval_id) { 'eval-id' }
  let(:event_type) { 'evaluation_completed' }
  let(:document_capture_session) do
    create(
      :document_capture_session,
      :socure,
      issuer: 'sp-issuer',
      socure_riskos_eval_id: 'eval-id',
    )
  end
  let(:body) do
    {
      event_id: SecureRandom.uuid,
      event_at: '2026-12-27T05:00:00Z',
      event_type:,
      data: SocureRiskosFixtures.evaluation(:docv_completed).merge('eval_id' => eval_id),
    }
  end

  subject(:deliver) do
    request.headers['Authorization'] = authorization
    post :create, params: body, as: :json
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      socure_docv_enabled: true,
      socure_riskos_webhook_bearer_token: token,
      socure_riskos_webhook_bearer_token_queue: ['old-token'],
      ruby_workers_idv_enabled: true,
    )
    allow(SocureRiskosEvaluationJob).to receive(:perform_later)
    document_capture_session
    stub_analytics
  end

  describe 'POST /api/webhooks/socure/riskos' do
    it 'checks the outcome of the evaluation that finished' do
      deliver

      expect(response).to have_http_status(:ok)
      expect(SocureRiskosEvaluationJob).to have_received(:perform_later).once.with(
        document_capture_session_uuid: document_capture_session.uuid,
        eval_id: 'eval-id',
      )
    end

    it 'logs the event without anything from the document' do
      deliver

      expect(@analytics).to have_logged_event(
        :idv_doc_auth_socure_webhook_received,
        socure_api: 'riskos',
        created_at: '2026-12-27T05:00:00Z',
        customer_user_id: document_capture_session.user.uuid,
        docv_transaction_token: document_capture_session.socure_docv_transaction_token,
        event_type: 'evaluation_completed',
        issuer: 'sp-issuer',
        user_id: document_capture_session.user.uuid,
        eval_id: 'eval-id',
      )
      expect(@analytics.events.to_json).to_not match(/Jane|Mertz|123456789|123123123/)
    end

    it 'runs the job right away when IdV workers are disabled' do
      allow(IdentityConfig.store).to receive(:ruby_workers_idv_enabled).and_return(false)
      expect(SocureRiskosEvaluationJob).to receive(:perform_now)

      deliver
    end

    context 'with an old token that is being rotated out' do
      let(:authorization) { 'Bearer old-token' }

      it 'accepts the webhook' do
        deliver

        expect(response).to have_http_status(:ok)
        expect(SocureRiskosEvaluationJob).to have_received(:perform_later)
      end
    end

    shared_examples 'an unauthorized webhook' do
      it 'returns unauthorized and does nothing' do
        deliver

        expect(response).to have_http_status(:unauthorized)
        expect(SocureRiskosEvaluationJob).to_not have_received(:perform_later)
        expect(@analytics).to_not have_logged_event(:idv_doc_auth_socure_webhook_received)
      end
    end

    context 'with the wrong token' do
      let(:authorization) { 'Bearer wrong' }

      it_behaves_like 'an unauthorized webhook'
    end

    context 'without a token' do
      let(:authorization) { nil }

      it_behaves_like 'an unauthorized webhook'
    end

    context 'when no token is configured' do
      let(:authorization) { 'Bearer ' }

      before do
        allow(IdentityConfig.store).to receive_messages(
          socure_riskos_webhook_bearer_token: '',
          socure_riskos_webhook_bearer_token_queue: [],
        )
      end

      it_behaves_like 'an unauthorized webhook'
    end

    context 'when the event is only a progress note' do
      let(:event_type) { 'case_notes_added' }

      before do
        body[:data] = { eval_id:, notes: 'Session Expired' }
      end

      it 'logs the progress and does nothing else' do
        deliver

        expect(SocureRiskosEvaluationJob).to_not have_received(:perform_later)
        expect(@analytics).to have_logged_event(
          :idv_doc_auth_socure_webhook_received,
          hash_including(
            event_type:,
            socure_api: 'riskos',
            capture_progress: 'Session Expired',
          ),
        )
      end

      it 'does not log other notes, which could say anything' do
        body[:data][:notes] = 'Jane Sample called about her license'

        deliver

        expect(@analytics).to have_logged_event(:idv_doc_auth_socure_webhook_received)
        expect(@analytics.events.to_json).to_not include('Jane')
      end
    end

    # A blank eval_id must not match the sessions that have none.
    ['unknown-eval-id', '', nil].each do |value|
      context "when the evaluation is #{value.inspect}" do
        let(:eval_id) { value }

        before { create(:document_capture_session, :socure) }

        it 'does nothing' do
          deliver

          expect(response).to have_http_status(:ok)
          expect(SocureRiskosEvaluationJob).to_not have_received(:perform_later)
        end
      end
    end

    it 'reports the error and asks RiskOS to send the webhook again when something fails' do
      allow(SocureRiskosEvaluationJob).to receive(:perform_later).and_raise('failed')
      expect(NewRelic::Agent).to receive(:notice_error)

      deliver

      expect(response).to have_http_status(:service_unavailable)
    end

    it 'keeps working after RiskOS is turned off, so that open captures can finish' do
      allow(IdentityConfig.store).to receive(:socure_riskos_enabled).and_return(false)

      deliver

      expect(SocureRiskosEvaluationJob).to have_received(:perform_later)
    end

    it 'does not exist when Socure DocV is disabled' do
      allow(IdentityConfig.store).to receive(:socure_docv_enabled).and_return(false)

      deliver

      expect(response).to have_http_status(:not_found)
    end
  end
end
