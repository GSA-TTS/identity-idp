require 'rails_helper'

# Runs identity verification with every Socure product on RiskOS, against the local mock.
RSpec.feature 'identity verification with Socure RiskOS', :js do
  include IdvStepHelper
  include IdvHelper
  include DocAuthHelper
  include SocureRiskosMockHelper

  let(:user) { user_with_2fa }

  def doc_auth_on_socure
    allow(IdentityConfig.store).to receive_messages(
      doc_auth_passport_vendor_lexis_nexis_percent: 0,
      doc_auth_passport_vendor_socure_percent: 100,
      doc_auth_passport_vendor_switching_enabled: true,
      doc_auth_vendor_lexis_nexis_percent: 0,
      doc_auth_vendor_socure_percent: 100,
      doc_auth_vendor_switching_enabled: true,
      ruby_workers_idv_enabled: false,
      socure_docv_enabled: true,
      socure_riskos_docv_use_case_key_id_only: 'id_only',
    )
  end

  context 'document capture', allow_browser_log: true do
    before do
      doc_auth_on_socure
      use_socure_riskos_mock(host: socure_riskos_mock_server_host, socure_riskos_docv_percent: 100)
    end

    context 'on the same device', driver: :headless_chrome_mobile do
      before do
        visit_idp_from_oidc_sp_with_basic
        sign_in_and_2fa_user(user)
        complete_doc_auth_steps_before_hybrid_handoff_step
        complete_choose_id_type_step
        click_idv_continue
      end

      it 'waits for the capture, gets the result from RiskOS and continues' do
        complete_socure_riskos_mock_capture(outcome: 'pass')

        expect(page).to have_current_path(idv_ssn_path)
        expect(socure_riskos_mock_evaluation_request('docv')).to have_been_made.once
      end

      it 'continues when RiskOS only decides to review' do
        complete_socure_riskos_mock_capture(outcome: 'review')

        expect(page).to have_current_path(idv_ssn_path)
      end

      it 'shows the error page and counts the attempt when the document fails' do
        complete_socure_riskos_mock_capture(outcome: 'fail')

        expect(page).to have_content(
          strip_tags(
            t(
              'doc_auth.rate_limit_warning_html',
              count: IdentityConfig.store.doc_auth_max_attempts - 1,
            ),
          ),
        )
        expect(RateLimiter.new(user:, rate_limit_type: :idv_doc_auth).attempts).to eq(1)
      end

      it 'keeps waiting and does not count an attempt when the link expires' do
        complete_socure_riskos_mock_capture(capture_status: 'SESSION_EXPIRED')

        expect(page).to have_current_path(idv_socure_document_capture_update_path)
        expect(page).to_not have_current_path(idv_ssn_path, wait: 2)
        expect(RateLimiter.new(user:, rate_limit_type: :idv_doc_auth).attempts).to eq(0)
      end
    end

    context 'on a phone' do
      let(:phone_number) { Features::SessionHelper::IAL1_USER_PHONE }

      before do
        allow(FeatureManagement).to receive(:doc_capture_polling_enabled?).and_return(true)
        allow(Telephony).to receive(:send_doc_auth_link).and_wrap_original do |impl, config|
          @sms_link = config[:link]
          impl.call(**config)
        end
      end

      it 'captures the document on the phone and continues on the computer' do
        perform_in_browser(:desktop) do
          visit_idp_from_oidc_sp_with_basic
          sign_in_and_2fa_user(user)
          complete_doc_auth_steps_before_hybrid_handoff_step
          clear_and_fill_in(:doc_auth_phone, phone_number)
          click_send_link
          expect(page).to have_content(t('doc_auth.headings.text_message'))
        end

        perform_in_browser(:mobile) do
          visit @sms_link
          complete_choose_id_type_step
          click_idv_continue
          complete_socure_riskos_mock_capture(outcome: 'pass')

          expect(page).to have_current_path(idv_hybrid_mobile_capture_complete_url)
        end

        perform_in_browser(:desktop) do
          expect(page).to have_current_path(idv_ssn_path, wait: 10)
        end
      end
    end
  end

  context 'identity resolution' do
    before do
      use_socure_riskos_mock(
        host: socure_riskos_mock_server_host,
        socure_riskos_kyc_percent: 100,
      )
      sign_in_and_2fa_user(user)
      complete_doc_auth_steps_before_ssn_step
      complete_ssn_step
    end

    context 'when Socure KYC is the vendor' do
      before do
        allow(IdentityConfig.store).to receive(:idv_resolution_default_vendor)
          .and_return(:socure_kyc)
      end

      it 'verifies the identity with RiskOS' do
        complete_verify_step

        expect(page).to have_current_path(idv_phone_path)
        expect(socure_riskos_mock_evaluation_request('kyc')).to have_been_made.once
      end

      it 'shows the warning page when the check fails' do
        set_socure_riskos_mock_outcomes(kyc: 'fail')
        complete_verify_step

        expect(page).to have_current_path(idv_session_errors_warning_path)
      end
    end

    context 'when another vendor fails and Socure KYC is the fallback' do
      before do
        allow(IdentityConfig.store).to receive_messages(
          idv_resolution_failover_enabled_percent: 100,
          idv_resolution_vendor_switching_enabled: true,
          idv_resolution_vendor_instant_verify_percent: 0,
          idv_resolution_vendor_instant_verify_ddp_percent: 50,
          idv_resolution_vendor_socure_kyc_percent: 50,
          lexisnexis_threatmetrix_base_url: 'https://example.com',
          lexisnexis_threatmetrix_org_id: 'test_org_id',
          lexisnexis_instant_verify_ddp_policy: 'test-policy',
        )
        reload_ab_tests
        allow_any_instance_of(Idv::VerifyInfoController).to receive(:proofing_vendor)
          .and_return(:instant_verify_ddp)
        @ddp_stub = stub_request(:post, 'https://example.com/api/attribute-query')
          .to_return(body: LexisNexisFixtures.ddp_instant_verify_error_response_json)
      end

      it 'verifies the identity with RiskOS after the first vendor' do
        complete_verify_step

        expect(page).to have_current_path(idv_phone_path)
        expect(@ddp_stub).to have_been_requested.once
        expect(socure_riskos_mock_evaluation_request('kyc')).to have_been_made.once
      end
    end
  end

  context 'phone precheck' do
    before do
      use_socure_riskos_mock(
        host: socure_riskos_mock_server_host,
        socure_riskos_phone_risk_percent: 100,
      )
      allow(IdentityConfig.store).to receive_messages(
        idv_phone_precheck_percent: 100,
        idv_address_primary_vendor: :socure,
      )
      sign_in_and_2fa_user(user)
      complete_doc_auth_steps_before_ssn_step
      complete_ssn_step
    end

    it 'skips the phone step when RiskOS Phone Risk passes' do
      complete_verify_step

      expect(page).to have_current_path(idv_enter_password_path)
      expect(socure_riskos_mock_evaluation_request('phone_risk')).to have_been_made.once
    end

    it 'asks for a phone when RiskOS Phone Risk fails' do
      set_socure_riskos_mock_outcomes(phone_risk: 'fail')
      complete_verify_step

      expect(page).to have_current_path(idv_phone_path)
    end
  end
end
