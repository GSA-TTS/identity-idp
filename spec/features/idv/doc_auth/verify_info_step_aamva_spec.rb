require 'rails_helper'

RSpec.feature 'verify_info step and verify_info_concern', :js do
  include IdvStepHelper
  include DocAuthHelper
  include IdvVendorRequestHelper

  let(:fake_analytics) { FakeAnalytics.new }
  let(:attempts_api_tracker) { AttemptsApiTrackingHelper::FakeAttemptsTracker.new }
  let(:user) { user_with_2fa }

  context 'when applicant has AAMVA verified attributes' do
    before do
      allow(IdentityConfig.store).to receive_messages(
        idv_aamva_get_to_yes_enabled_vendors: ['instant_verify', 'instant_verify_ddp'],
        proofer_mock_fallback: false,
        idv_resolution_default_vendor: :instant_verify,
        idv_resolution_vendor_switching_enabled: false,
      )
      reload_ab_tests
      stub_aamva_request(AamvaFixtures.verification_response)
      allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(fake_analytics)

      visit_idp_from_sp_with_ial2(:oidc)
      sign_in_and_2fa_user(user)
      complete_doc_auth_steps_before_welcome_step
      click_idv_continue # Acknowledge mail-only alert
      complete_welcome_step
      complete_agreement_step
      complete_hybrid_handoff_step
      complete_choose_id_type_step
      complete_document_capture_step
      complete_ssn_step
    end

    context 'with resolution failover enabled' do
      let(:primary_response) { LexisNexisFixtures.ddp_instant_verify_error_response_json }
      let(:socure_status) { 200 }
      let(:socure_stub) do
        stub_request(:post, 'https://sandbox.socure.test/api/3.0/EmailAuthScore').to_return(
          status: socure_status,
          headers: { 'Content-Type' => 'application/json' },
          body: {
            referenceId: 'failover-reference',
            kyc: {
              reasonCodes: ['I200'],
              fieldValidations: {
                firstName: 0.99,
                surName: 0.99,
                streetAddress: 0.99,
                city: 0.99,
                state: 0.99,
                zip: 0.99,
                dob: 0.99,
                ssn: 0.99,
              },
            },
          }.to_json,
        )
      end
      let(:ddp_stub) do
        stub_request(:post, 'https://example.com/api/attribute-query')
          .to_return(body: primary_response)
      end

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
          idv_phone_precheck_percent: 0,
        )
        reload_ab_tests
        allow_any_instance_of(Idv::VerifyInfoController).to receive(:proofing_vendor)
          .and_return(:instant_verify_ddp)
        ddp_stub
        socure_stub
      end

      after do
        reload_ab_tests_with_real_config
      end

      it 'continues after failover and logs the selected vendor and both attempts' do
        complete_verify_step

        expect(page).to have_current_path(idv_phone_path)
        expect(ddp_stub).to have_been_requested.once
        expect(socure_stub).to have_been_requested.once
        expect(fake_analytics).to have_logged_event(
          'IdV: doc auth verify proofing results',
          hash_including(
            success: true,
            proofing_results: hash_including(
              context: hash_including(
                stages: hash_including(
                  resolution: hash_including(
                    vendor_name: 'socure_kyc',
                    attempted_vendors: ['instant_verify_ddp', 'socure_kyc'],
                    failover_available: true,
                    failover_used: true,
                    attempts: hash_including(
                      instant_verify_ddp: hash_including(success: false),
                      socure_kyc: hash_including(success: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        )
      end

      context 'when AAMVA rescues the primary' do
        let(:primary_response) do
          LexisNexisFixtures.ddp_instant_verify_date_of_birth_fail_response_json
        end

        it 'continues without calling the fallback provider' do
          complete_verify_step

          expect(page).to have_current_path(idv_phone_path)
          expect(ddp_stub).to have_been_requested.once
          expect(socure_stub).not_to have_been_requested
        end
      end

      context 'when both providers fail' do
        let(:socure_status) { 500 }

        it 'shows the existing exception page after exhausting providers' do
          complete_verify_step

          expect(page).to have_current_path(idv_session_errors_exception_path)
          expect(ddp_stub).to have_been_requested.once
          expect(socure_stub).to have_been_requested.once
        end
      end
    end

    context 'when instant verify fails with attributes covered by AAMVA' do
      let(:instant_verify_response) do
        LexisNexisFixtures.instant_verify_date_of_birth_fail_response_json
      end

      before do
        stub_instant_verify_request(instant_verify_response)
      end

      it('passes the verify info step') do
        complete_verify_step
        expect(page).to have_current_path(idv_phone_path)
      end
    end

    context 'when instant verify fails on the address' do
      let(:instant_verify_response) do
        LexisNexisFixtures.instant_verify_address_fail_response_json
      end

      # Everything AamvaFixtures.verification_response marks as matching.
      let(:aamva_verified_attributes) do
        %w[
          address document_type_received dob eye_color first_name height last_name middle_name
          name_suffix sex state_id_expiration state_id_issued state_id_number weight
        ]
      end

      before do
        stub_instant_verify_request(instant_verify_response)
      end

      context 'when the user has not edited their address' do
        it 'passes the verify info step because AAMVA verified the same address' do
          complete_verify_step

          expect(page).to have_current_path(idv_phone_path)
          expect(fake_analytics).to have_logged_event(
            'IdV: doc auth verify proofing results',
            hash_including(
              success: true,
              address_edited: false,
              proofing_results: hash_including(
                context: hash_including(
                  resolution_adjudication_reason: 'state_id_covers_failed_resolution',
                  stages: hash_including(
                    resolution: hash_including(
                      success: false,
                      can_pass_with_additional_verification: true,
                      attributes_requiring_additional_verification: ['address'],
                    ),
                  ),
                ),
                biographical_info: hash_including(
                  state_id_verified_attributes: match_array(aamva_verified_attributes),
                ),
              ),
            ),
          )
        end
      end

      context 'when the user has edited their address' do
        before do
          click_link t('idv.buttons.change_address_label')
          fill_in 'idv_form_zipcode', with: '12345'
          click_button t('forms.buttons.submit.update')

          expect(page).to have_current_path(idv_verify_info_path)
        end

        it 'fails the verify info step because AAMVA never saw the edited address' do
          complete_verify_step

          expect(page).to have_current_path(idv_session_errors_warning_path)
        end

        it 'omits the address from the verified attributes it logs' do
          complete_verify_step

          expect(fake_analytics).to have_logged_event(
            'IdV: doc auth verify proofing results',
            hash_including(
              success: false,
              address_edited: true,
              proofing_results: hash_including(
                context: hash_including(
                  resolution_adjudication_reason: 'fail_resolution_without_state_id_coverage',
                  stages: hash_including(
                    resolution: hash_including(
                      success: false,
                      can_pass_with_additional_verification: true,
                      attributes_requiring_additional_verification: ['address'],
                    ),
                  ),
                ),
                biographical_info: hash_including(
                  state_id_verified_attributes:
                    match_array(aamva_verified_attributes - ['address']),
                ),
              ),
            ),
          )
        end
      end
    end

    context 'when instant verify fails with attributes not covered by AAMVA' do
      let(:instant_verify_response) do
        LexisNexisFixtures.instant_verify_identity_not_found_response_json
      end

      before do
        stub_instant_verify_request(instant_verify_response)
      end

      it('fails the verify info step') do
        complete_verify_step

        expect(page).to have_current_path(idv_session_errors_warning_path)
        expect_step_indicator_current_step(t('step_indicator.flows.idv.verify_info'))
        click_on t('idv.failure.button.warning')

        expect(page).to have_current_path(idv_verify_info_path)
      end
    end
  end
end
