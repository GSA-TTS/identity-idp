# Requires `user` and `riskos_session`, the document capture session the page uses.
RSpec.shared_examples 'a document capture page that can use RiskOS' do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }
  let(:capture_url) { 'https://verify.socure.test/#/dv/00000004-0000-4000-8000-000000000000' }
  let(:docv_percent) { 100 }
  let(:flow_name) { 'id_only' }

  before do
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_enabled: true,
      socure_riskos_docv_percent: docv_percent,
      socure_riskos_docv_use_case_key_id_only: flow_name,
    )
    reload_ab_tests
    stub_request(:post, evaluation_url).to_return(
      status: 201,
      body: SocureRiskosFixtures.evaluation(:docv_paused).to_json,
      headers: { 'Content-Type' => 'application/json' },
    )
    stub_request(:post, fake_socure_endpoint).to_return(
      status: 200,
      body: { data: { docvTransactionToken: 'legacy-token', url: 'https://legacy.test' } }.to_json,
    )
  end

  it 'starts the capture on RiskOS and stores the evaluation ID' do
    get :show

    expect(response).to have_http_status(:ok)
    expect(WebMock).to_not have_requested(:post, fake_socure_endpoint)
    expect(riskos_session.reload).to have_attributes(
      socure_riskos_eval_id: '00000003-0000-4000-8000-000000000000',
      socure_docv_transaction_token: '00000004-0000-4000-8000-000000000000',
      socure_docv_capture_app_url: capture_url,
    )
    expect(@analytics).to have_logged_event(
      :idv_socure_document_request_submitted,
      hash_including(
        success: true,
        vendor: 'Socure',
        use_case_key: 'id_only',
        reference_id: '00000005-0000-4000-8000-000000000000',
        socure_api: 'riskos',
        eval_id: '00000003-0000-4000-8000-000000000000',
      ),
    )
  end

  it 'forgets the last result, so that a retry waits for its own' do
    riskos_session.store_failed_auth_data(
      front_image_fingerprint: nil,
      back_image_fingerprint: nil,
      passport_image_fingerprint: nil,
      selfie_image_fingerprint: nil,
      doc_auth_success: false,
      selfie_status: :not_processed,
      attempt: 1,
    )

    get :show

    expect(riskos_session.reload.load_result).to be_nil
  end

  it 'resumes a capture that is already open' do
    riskos_session.update!(
      socure_docv_capture_app_url: 'https://verify.socure.test/open',
      socure_riskos_eval_id: 'open-eval-id',
    )

    get :show

    expect(WebMock).to_not have_requested(:post, evaluation_url)
    expect(riskos_session.reload.socure_riskos_eval_id).to eq('open-eval-id')
  end

  shared_examples 'a capture on the legacy API' do
    it 'uses the legacy API and clears any evaluation ID' do
      riskos_session.update!(socure_riskos_eval_id: 'old-eval-id')

      get :show

      expect(WebMock).to_not have_requested(:post, evaluation_url)
      expect(riskos_session.reload).to have_attributes(
        socure_riskos_eval_id: nil,
        socure_docv_transaction_token: 'legacy-token',
        socure_docv_capture_app_url: 'https://legacy.test',
      )
    end

    it 'logs the legacy API, whichever A/B test group the user is in' do
      get :show

      expect(@analytics).to have_logged_event(
        :idv_socure_document_request_submitted,
        hash_including(socure_api: 'legacy'),
      )
    end
  end

  context 'when the user is not in the RiskOS percentage' do
    let(:docv_percent) { 0 }

    it_behaves_like 'a capture on the legacy API'
  end

  context 'when the RiskOS flow is not configured' do
    let(:flow_name) { '' }

    it_behaves_like 'a capture on the legacy API'
  end

  context 'when the user chose a mobile driver license' do
    before do
      riskos_session.update!(document_type_requested: Idp::Constants::DocumentTypes::MDL)
    end

    it_behaves_like 'a capture on the legacy API'
  end

  context 'when RiskOS cannot start the capture' do
    before do
      stub_request(:post, evaluation_url).to_return(
        status: 200,
        body: SocureRiskosFixtures.evaluation(:docv_request_failed).to_json,
        headers: { 'Content-Type' => 'application/json' },
      )
    end

    it 'shows the existing error page' do
      get :show

      expect(response.location).to include('error_code=url_not_found')
      expect(riskos_session.reload.socure_riskos_eval_id).to be_nil
      expect(@analytics).to have_logged_event(
        :idv_socure_document_request_submitted,
        hash_including(success: false, socure_api: 'riskos'),
      )
    end
  end
end
