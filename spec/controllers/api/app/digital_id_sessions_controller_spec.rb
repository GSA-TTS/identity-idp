require 'rails_helper'

RSpec.describe Api::App::DigitalIdSessionsController do
  let(:attested) { true }
  let(:settings) { {} }
  let(:params) { { consent_given: true } }

  before do
    allow(IdentityConfig.store).to receive_messages(
      native_app_digital_id_sessions_enabled: true,
      native_app_attestation_enabled: true,
      digital_id_in_app_enabled: true,
      passport_chip_in_app_enabled: true,
      **settings,
    )
    allow(controller).to receive_messages(
      app_attested?: attested, attested_key_id: attested ? 'phone-1' : nil,
    )
    stub_analytics
  end

  subject(:action) { post :create, params:, as: :json }

  it 'starts a check that belongs to no account' do
    expect { action }.to change { DocumentCaptureSession.where(user: nil).count }.by(1)

    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to eq(
      'document_capture_session_uuid' => DocumentCaptureSession.last.uuid, 'expires_in' => 900,
    )
    expect(@analytics).to have_logged_event(:app_digital_id_session_started, success: true)
  end

  shared_examples 'a refusal' do |status, body|
    it "answers #{status} and starts nothing" do
      expect { action }.not_to change(DocumentCaptureSession, :count)

      expect(response).to have_http_status(status)
      expect(response.parsed_body).to eq(body) if body
    end
  end

  context 'with the feature off' do
    let(:settings) { { native_app_digital_id_sessions_enabled: false } }

    it_behaves_like 'a refusal', :not_found
  end

  context 'when the server takes neither kind of ID from the app' do
    let(:settings) { { digital_id_in_app_enabled: false, passport_chip_in_app_enabled: false } }

    it_behaves_like 'a refusal', :service_unavailable, 'error' => 'unavailable'
  end

  context 'when the server takes only one kind of ID from the app' do
    let(:settings) { { passport_chip_in_app_enabled: false } }

    it 'starts a check' do
      action

      expect(response).to have_http_status(:created)
    end
  end

  context 'with an app that is too old' do
    let(:settings) { { passport_chip_minimum_app_version: '2.0' } }

    it_behaves_like 'a refusal', :upgrade_required,
                    'error' => 'upgrade_required', 'minimum_version' => '2.0'
  end

  context 'without a verified app attestation' do
    let(:attested) { false }

    it_behaves_like 'a refusal', :forbidden, 'error' => 'attestation'

    it 'logs why' do
      action

      expect(@analytics).to have_logged_event(
        :app_digital_id_session_started, success: false, error: :attestation
      )
    end
  end

  [{}, { consent_given: false }, { consent_given: 'true' }, { consent_given: 1 }].each do |given|
    context "without consent, when the app sends #{given.to_json}" do
      let(:params) { given }

      it_behaves_like 'a refusal', :unprocessable_content, 'error' => 'consent_required'

      it 'logs why, and counts no try against the phone' do
        action

        expect(@analytics).to have_logged_event(
          :app_digital_id_session_started, success: false, error: :consent_required
        )
        rate_limiter = RateLimiter.new(
          target: 'app-attestation-phone-1', rate_limit_type: :idv_doc_auth,
        )
        expect(rate_limiter.attempts).to eq(0)
      end
    end
  end

  context 'with a phone that has tried too many times' do
    before do
      RateLimiter.new(target: 'app-attestation-phone-1', rate_limit_type: :idv_doc_auth)
        .increment_to_limited!
    end

    it_behaves_like 'a refusal', :too_many_requests, 'error' => 'rate_limited'
  end
end
