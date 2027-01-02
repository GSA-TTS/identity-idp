require 'rails_helper'

RSpec.feature 'verify_info step and verify_info_concern', :js, :skip_earlier_idv_steps do
  include IdvStepHelper
  include DocAuthHelper
  include IdvVendorRequestHelper

  let(:fake_analytics) { FakeAnalytics.new }
  let(:attempts_api_tracker) { AttemptsApiTrackingHelper::FakeAttemptsTracker.new }
  let(:user) { user_with_2fa }

  context 'no outage' do
    before do
      allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(fake_analytics)
      allow_any_instance_of(ApplicationController).to receive(:attempts_api_tracker).and_return(
        attempts_api_tracker,
      )
      sign_in_and_2fa_user(user)
      complete_doc_auth_steps_before_ssn_step
    end

    context 'when phone pre-check is enabled' do
      let(:phonerisk_risk_score) { 0 }
      let(:phonerisk_correlation_score) { 1.0 }
      let(:phonerisk_response) do
        {
          status: 200,
          body: {
            referenceId: 'some-reference-id',
            namePhoneCorrelation: {
              reasonCodes: [],
              score: phonerisk_correlation_score,
            },
            phoneRisk: {
              reasonCodes: [],
              score: phonerisk_risk_score,
              signals: {
                phone: {},
              },
            },
            customerProfile: {
              customerUserId: user.uuid,
            },
          }.to_json,
          headers: {
            'Content-Type': 'application/json',
          },
        }
      end

      before do
        allow(IdentityConfig.store).to receive(:idv_phone_precheck_percent).and_return(100)
      end

      context 'when user does not have a phone number for pre-check' do
        let(:user) do
          create(:user, :with_backup_code)
        end

        it 'redirects user to the phone step' do
          complete_ssn_step
          complete_verify_step
          expect(page).to have_current_path(idv_phone_path)
        end
      end

      context 'when user fails phone pre-check' do
        let(:user) do
          create(:user, :fully_registered, with: { phone: '703-555-5555' })
        end

        it 'redirects user to the phone step' do
          complete_ssn_step
          complete_verify_step
          expect(page).to have_current_path(idv_phone_path)

          prefilled_phone = page.find(id: 'idv_phone_form_phone').value
          expect(prefilled_phone).to eq('')
        end

        context 'when secondary vendor is enabled' do
          let(:phonerisk_risk_score) { 1.0 }
          let(:phonerisk_correlation_score) { 0 }
          before do
            allow(IdentityConfig.store).to receive(:idv_address_secondary_vendor)
              .and_return(:socure)

            stub_request(:post, 'https://sandbox.socure.test/api/3.0/EmailAuthScore')
              .to_return(phonerisk_response)
          end

          it 'redirects user to the phone step' do
            expect_any_instance_of(Proofing::Socure::IdPlus::Proofers::PhoneRiskProofer)
              .to receive(:proof).and_call_original
            complete_ssn_step
            complete_verify_step
            expect(page).to have_current_path(idv_phone_path)

            prefilled_phone = page.find(id: 'idv_phone_form_phone').value
            expect(prefilled_phone).to eq('')
          end
        end
      end

      context 'when phone pre-check number is valid' do
        it 'redirects the user to enter password page' do
          expect_any_instance_of(Proofing::Socure::IdPlus::Proofers::PhoneRiskProofer)
            .not_to receive(:proof)
          complete_ssn_step
          complete_verify_step
          expect(page).to have_current_path(idv_enter_password_path)
        end

        # Skipping the phone step means there is no phone confirmation session, which used to
        # leave the account verified alert without a phone number. See LG-17798.
        it 'sends the account verified alert with the precheck phone' do
          allow(UserAlerts::AlertUserAboutAccountVerified).to receive(:call).and_call_original

          complete_ssn_step
          complete_verify_step
          expect(page).to have_current_path(idv_enter_password_path)

          complete_enter_password_step(user)

          # best_effort_phone falls back to the default phone configuration, which is what the
          # precheck ran against.
          expect(UserAlerts::AlertUserAboutAccountVerified).to have_received(:call).with(
            profile: user.reload.active_profile,
            phone: user.default_phone_configuration.formatted_phone,
          )
        end

        context 'when secondary vendor is enabled' do
          let(:user) do
            create(:user, :fully_registered, with: { phone: '703-555-5555' })
          end

          before do
            allow(IdentityConfig.store).to receive(:idv_address_secondary_vendor)
              .and_return(:socure)

            stub_request(:post, 'https://sandbox.socure.test/api/3.0/EmailAuthScore')
              .to_return(phonerisk_response)
          end

          it 'redirects the user to enter password page' do
            expect_any_instance_of(Proofing::Socure::IdPlus::Proofers::PhoneRiskProofer)
              .to receive(:proof).and_call_original
            complete_ssn_step
            complete_verify_step
            expect(page).to have_current_path(idv_enter_password_path)
          end
        end
      end

      context 'hybrid mobile flow', skip_earlier_idv_steps: false do
        before do
          allow(Telephony).to receive(:send_doc_auth_link).and_wrap_original do |impl, config|
            @sms_link = config[:link]
            impl.call(**config)
          end.at_least(1).times
        end

        context 'when precheck fail' do
          context 'with hybrid handoff number' do
            it 'it redirects to phone page' do
              perform_in_browser(:desktop) do
                sign_in_and_2fa_user(user)
                complete_doc_auth_steps_before_hybrid_handoff_step
                clear_and_fill_in(:doc_auth_phone, '703-555-5555')
                click_send_link
                expect(page).to have_current_path(idv_link_sent_path)
              end

              expect(@sms_link).to be_present

              perform_in_browser(:mobile) do
                visit @sms_link
                expect(page).to have_current_path(idv_hybrid_mobile_choose_id_type_url)
                complete_choose_id_type_step
                expect(page).to have_current_path(idv_hybrid_mobile_document_capture_url)

                attach_and_submit_images
                expect(page).to have_current_path(idv_hybrid_mobile_capture_complete_url)
              end

              perform_in_browser(:desktop) do
                click_idv_continue
                expect(page).to_not have_content(t('doc_auth.headings.text_message'), wait: 10)
                expect(page).to have_current_path(idv_ssn_path)

                fill_out_ssn_form_ok
                click_idv_continue

                expect(page).to have_content(t('headings.verify'))
                complete_verify_step

                expect(page).to have_current_path(idv_phone_path)
                prefilled_phone = page.find(id: 'idv_phone_form_phone').value

                # prefills with mfa phone
                expect(
                  PhoneFormatter.format(prefilled_phone),
                ).to eq(
                  PhoneFormatter.format(user.default_phone_configuration.phone),
                )
              end
            end
          end

          context 'with mfa number' do
            let(:user) do
              create(:user, :fully_registered, with: { phone: '703-555-5555' })
            end
            it 'it redirects to phone page' do
              perform_in_browser(:desktop) do
                sign_in_and_2fa_user(user)
                complete_doc_auth_steps_before_hybrid_handoff_step
                click_send_link
                expect(page).to have_current_path(idv_link_sent_path)
              end

              expect(@sms_link).to be_present

              perform_in_browser(:mobile) do
                visit @sms_link
                expect(page).to have_current_path(idv_hybrid_mobile_choose_id_type_url)
                complete_choose_id_type_step
                expect(page).to have_current_path(idv_hybrid_mobile_document_capture_url)

                attach_and_submit_images
                expect(page).to have_current_path(idv_hybrid_mobile_capture_complete_url)
              end

              perform_in_browser(:desktop) do
                click_idv_continue
                expect(page).to_not have_content(t('doc_auth.headings.text_message'), wait: 10)
                expect(page).to have_current_path(idv_ssn_path)

                fill_out_ssn_form_ok
                click_idv_continue

                expect(page).to have_content(t('headings.verify'))
                complete_verify_step

                expect(page).to have_current_path(idv_phone_path)
                prefilled_phone = page.find(id: 'idv_phone_form_phone').value

                expect(prefilled_phone).to eq('')
              end
            end
          end
        end

        context 'when precheck is successful' do
          before do
            allow(IdentityConfig.store)
              .to receive(:idv_phone_confirmation_manual_review_validity_hours).and_return(1)
          end

          it 'it redirects to enter password page' do
            perform_in_browser(:desktop) do
              sign_in_and_2fa_user(user)
              complete_doc_auth_steps_before_hybrid_handoff_step
              clear_and_fill_in(:doc_auth_phone, '+1 415-555-0199')
              click_send_link
              expect(page).to have_current_path(idv_link_sent_path)
            end

            expect(@sms_link).to be_present

            perform_in_browser(:mobile) do
              visit @sms_link
              expect(page).to have_current_path(idv_hybrid_mobile_choose_id_type_url)
              complete_choose_id_type_step
              expect(page).to have_current_path(idv_hybrid_mobile_document_capture_url)

              attach_and_submit_images
              expect(page).to have_current_path(idv_hybrid_mobile_capture_complete_url)
            end

            perform_in_browser(:desktop) do
              click_idv_continue
              expect(page).to_not have_content(t('doc_auth.headings.text_message'), wait: 10)
              expect(page).to have_current_path(idv_ssn_path)

              fill_out_ssn_form_ok
              click_idv_continue

              expect(page).to have_content(t('headings.verify'))
              complete_verify_step

              expect(page).to have_current_path(idv_enter_password_path)
            end
          end
        end
      end

      context 'when user phone number has been manually reviewed' do
        let(:manually_reviewed_phone_users) { Idv::ManuallyReviewedPhoneUserSet.new }
        before do
          manually_reviewed_phone_users.add_user!(user_uuid: user.uuid)
        end

        after do
          manually_reviewed_phone_users.remove_user!(user_uuid: user.uuid)
        end

        context 'a user is manual review has expired' do
          it 'proofs user phone' do
            expect(Proofing::AddressProofer).to receive(:new).and_call_original
            complete_ssn_step
            complete_verify_step
            expect(page).to have_current_path(idv_enter_password_path)
          end
        end

        context 'a user is manual review is still valid' do
          before do
            allow(IdentityConfig.store)
              .to receive(:idv_phone_confirmation_manual_review_validity_hours).and_return(1)
          end

          it 'does not proof user phone redirects the user to phone page' do
            expect(Proofing::AddressProofer).not_to receive(:new)
            complete_ssn_step
            complete_verify_step
            expect(page).to have_current_path(idv_phone_path)
          end
        end
      end
    end
  end
end
