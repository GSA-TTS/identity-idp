require 'rails_helper'

RSpec.feature 'incode document capture step', :js, driver: :headless_chrome_mobile do
  include IdvStepHelper
  include DocAuthHelper

  let(:user) { user_with_2fa }
  let(:fake_analytics) { FakeAnalytics.new }
  let(:incode_api_key) { 'test-incode-api-key' }
  let(:incode_api_url) { 'https://fake-incode-api.test/0' }
  let(:incode_flow_id) { 'test-flow-id' }
  let(:incode_session_token) { 'fake-server-incode-session-token' }

  before do
    allow(IdentityConfig.store).to receive_messages(
      incode_enabled: true,
      incode_api_key:,
      incode_api_url:,
      incode_flow_id:,
      incode_sdk_url: '',
      doc_auth_vendor: Idp::Constants::Vendors::INCODE,
      doc_auth_vendor_default: Idp::Constants::Vendors::INCODE,
      doc_auth_vendor_incode_percent: 100,
      doc_auth_vendor_lexis_nexis_percent: 0,
      doc_auth_vendor_switching_enabled: true,
      doc_auth_passport_vendor_default: Idp::Constants::Vendors::INCODE,
      doc_auth_passport_vendor_incode_percent: 100,
      doc_auth_passport_vendor_lexis_nexis_percent: 0,
      doc_auth_passport_vendor_switching_enabled: true,
      dos_passport_composite_healthcheck_endpoint: '',
      doc_auth_desktop_test_mode: true,
    )
    stub_request(:post, "#{incode_api_url}/omni/start").to_return(
      status: 200,
      headers: { 'Content-Type' => 'application/json' },
      body: { token: incode_session_token, interviewId: 'interview-123' }.to_json,
    )
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(fake_analytics)
    reload_ab_tests
  end

  it 'allows a user to submit a State ID via Incode WebSDK and redirects to update' do
    sign_in_and_2fa_user(user)
    complete_doc_auth_steps_before_hybrid_handoff_step
    complete_choose_id_type_step

    expect(page).to have_current_path(idv_incode_document_capture_path)
    expect(page).to have_css(
      "#incode-document-capture[data-id-type='#{Idp::Constants::DocumentTypes::STATE_ID_CARD}']" \
      "[data-session-token='#{incode_session_token}']",
      visible: :all,
    )

    dcs = user.document_capture_sessions.last
    expect(dcs.doc_auth_vendor).to eq(Idp::Constants::Vendors::INCODE)
    expect(
      a_request(:post, "#{incode_api_url}/omni/start").with(
        headers: { 'x-api-key' => incode_api_key },
        body: {
          countryCode: 'ALL',
          configurationId: incode_flow_id,
          externalCustomerId: user.uuid,
          customFields: {
            externalId: dcs.uuid,
            externalCustomerId: user.uuid,
          },
        }.to_json,
      ),
    ).to have_been_made.once

    stored_result = DocumentCaptureSessionResult.new(
      id: SecureRandom.uuid,
      success: true,
      doc_auth_success: true,
      selfie_status: :none,
      pii: Idp::Constants::MOCK_IDV_APPLICANT,
      attention_with_barcode: false,
      aamva_status: :passed,
    )
    EncryptedRedisStructStorage.store(stored_result)
    dcs.update!(result_id: stored_result.id)

    # Simulate Incode WebSDK completing front + back State ID capture and redirecting to #update
    page.execute_script(<<~JS)
      window.capturedSides = [];
      window.capturedToken = null;
      window.OnBoarding = {
        create: function(config) {
          window.capturedCreateConfig = config;
          return {
            initialize: function() { return Promise.resolve(); },
            sendFingerprint: function(opts) {
              window.capturedToken = opts.token;
              return Promise.resolve();
            },
            renderCamera: function(side, container, options) {
              window.capturedSides.push(side);
              if (side === 'front') {
                options.onSuccess();
              } else {
                window.completeBackCapture = options.onSuccess;
              }
            },
            processId: function() {
              return Promise.resolve({ success: true });
            }
          };
        }
      };
      window.initializeIncodeDocumentCapture();
    JS

    expect(page.evaluate_script('window.capturedCreateConfig')).to eq('apiURL' => incode_api_url)
    expect(page.evaluate_script('window.capturedToken')).to eq(incode_session_token)
    expect(page.evaluate_script('window.capturedSides')).to eq(['front', 'back'])

    page.execute_script('window.completeBackCapture()')

    expect(page).to have_current_path(idv_ssn_path)
    expect(fake_analytics).to have_logged_event(
      'IdV: doc auth document_capture visited',
      hash_including(step: 'incode_document_capture'),
    )
    expect(fake_analytics).to have_logged_event(
      'IdV: doc auth document_capture submitted',
      hash_including(step: 'incode_document_capture', success: true),
    )
  end

  it 'allows a user to submit a passport via Incode WebSDK and redirects to update' do
    sign_in_and_2fa_user(user)
    complete_doc_auth_steps_before_hybrid_handoff_step
    complete_choose_id_type_step(choose_id_type: Idp::Constants::DocumentTypes::PASSPORT)

    expect(page).to have_current_path(idv_incode_document_capture_path)
    expect(page).to have_css(
      "#incode-document-capture[data-id-type='#{Idp::Constants::DocumentTypes::PASSPORT}']" \
      "[data-session-token='#{incode_session_token}']",
      visible: :all,
    )

    dcs = user.document_capture_sessions.last
    expect(dcs.doc_auth_vendor).to eq(Idp::Constants::Vendors::INCODE)
    expect(dcs.passport_book_requested?).to eq(true)

    stored_result = DocumentCaptureSessionResult.new(
      id: SecureRandom.uuid,
      success: true,
      doc_auth_success: true,
      selfie_status: :none,
      pii: Idp::Constants::MOCK_IDV_APPLICANT_WITH_PASSPORT,
      attention_with_barcode: false,
      mrz_status: :pass,
    )
    EncryptedRedisStructStorage.store(stored_result)
    dcs.update!(result_id: stored_result.id)

    page.execute_script(<<~JS)
      window.capturedSides = [];
      window.capturedToken = null;
      window.OnBoarding = {
        create: function(config) {
          window.capturedCreateConfig = config;
          return {
            initialize: function() { return Promise.resolve(); },
            sendFingerprint: function(opts) {
              window.capturedToken = opts.token;
              return Promise.resolve();
            },
            renderCamera: function(side, container, options) {
              window.capturedSides.push(side);
              window.completePassportCapture = options.onSuccess;
            },
            processId: function() {
              return Promise.resolve({ success: true });
            }
          };
        }
      };
      window.initializeIncodeDocumentCapture();
    JS

    expect(page.evaluate_script('window.capturedCreateConfig')).to eq('apiURL' => incode_api_url)
    expect(page.evaluate_script('window.capturedToken')).to eq(incode_session_token)
    expect(page.evaluate_script('window.capturedSides')).to eq(['passport'])

    page.execute_script('window.completePassportCapture()')

    expect(page).to have_current_path(idv_ssn_path)
    expect(fake_analytics).to have_logged_event(
      'IdV: doc auth document_capture visited',
      hash_including(step: 'incode_document_capture'),
    )
    expect(fake_analytics).to have_logged_event(
      'IdV: doc auth document_capture submitted',
      hash_including(step: 'incode_document_capture', success: true),
    )
  end

  it 'allows a user to submit a passport card via Incode WebSDK and redirects to update' do
    sign_in_and_2fa_user(user)
    complete_doc_auth_steps_before_hybrid_handoff_step
    complete_choose_id_type_step(choose_id_type: Idp::Constants::DocumentTypes::PASSPORT_CARD)

    expect(page).to have_current_path(idv_incode_document_capture_path)
    expect(page).to have_css(
      "#incode-document-capture[data-id-type='#{Idp::Constants::DocumentTypes::PASSPORT_CARD}']" \
      "[data-session-token='#{incode_session_token}']",
      visible: :all,
    )

    dcs = user.document_capture_sessions.last
    expect(dcs.doc_auth_vendor).to eq(Idp::Constants::Vendors::INCODE)
    expect(dcs.passport_card_requested?).to eq(true)

    stored_result = DocumentCaptureSessionResult.new(
      id: SecureRandom.uuid,
      success: true,
      doc_auth_success: true,
      selfie_status: :none,
      pii: Idp::Constants::MOCK_IDV_APPLICANT_WITH_PASSPORT.merge(
        document_type_received: Idp::Constants::DocumentTypes::PASSPORT_CARD,
      ),
      attention_with_barcode: false,
      mrz_status: :pass,
    )
    EncryptedRedisStructStorage.store(stored_result)
    dcs.update!(result_id: stored_result.id)

    page.execute_script(<<~JS)
      window.capturedSides = [];
      window.capturedToken = null;
      window.OnBoarding = {
        create: function(config) {
          window.capturedCreateConfig = config;
          return {
            initialize: function() { return Promise.resolve(); },
            sendFingerprint: function(opts) {
              window.capturedToken = opts.token;
              return Promise.resolve();
            },
            renderCamera: function(side, container, options) {
              window.capturedSides.push(side);
              if (side === 'front') {
                options.onSuccess();
              } else {
                window.completeBackCapture = options.onSuccess;
              }
            },
            processId: function() {
              return Promise.resolve({ success: true });
            }
          };
        }
      };
      window.initializeIncodeDocumentCapture();
    JS

    expect(page.evaluate_script('window.capturedCreateConfig')).to eq('apiURL' => incode_api_url)
    expect(page.evaluate_script('window.capturedToken')).to eq(incode_session_token)
    expect(page.evaluate_script('window.capturedSides')).to eq(['front', 'back'])

    page.execute_script('window.completeBackCapture()')

    expect(page).to have_current_path(idv_ssn_path)
    expect(fake_analytics).to have_logged_event(
      'IdV: doc auth document_capture visited',
      hash_including(step: 'incode_document_capture'),
    )
    expect(fake_analytics).to have_logged_event(
      'IdV: doc auth document_capture submitted',
      hash_including(step: 'incode_document_capture', success: true),
    )
  end

  it 'shows the failure retry screen on failed submission and rate limits after max attempts' do
    sign_in_and_2fa_user(user)
    complete_doc_auth_steps_before_hybrid_handoff_step
    complete_choose_id_type_step

    expect(page).to have_current_path(idv_incode_document_capture_path)

    visit idv_incode_document_capture_update_path

    expect(page).to have_current_path(idv_incode_document_capture_errors_path)
    expect(page).to have_content(t('doc_auth.headers.unreadable_id'))
    expect(page).to have_link(
      t('idv.failure.button.warning'),
      href: idv_incode_document_capture_path,
    )

    click_link t('idv.failure.button.warning')
    expect(page).to have_current_path(idv_incode_document_capture_path)

    rate_limiter = RateLimiter.new(user:, rate_limit_type: :idv_doc_auth)
    (RateLimiter.max_attempts(:idv_doc_auth) - 2).times { rate_limiter.increment! }

    visit idv_incode_document_capture_update_path

    expect(page).to have_current_path(idv_session_errors_rate_limited_path)
    expect(page).to have_content(t('doc_auth.errors.rate_limited_heading'))
  end
end
