require 'rails_helper'
require 'axe-rspec'

RSpec.describe 'In Person Proofing', js: true do
  include IdvStepHelper
  include IdvVendorRequestHelper
  include SpAuthHelper
  include InPersonHelper
  include UspsIppHelper

  let(:ipp_service_provider) { create(:service_provider, :active, :in_person_proofing_enabled) }
  let(:user) { user_with_2fa }

  before do
    allow(IdentityConfig.store).to receive(:in_person_proofing_enabled).and_return(true)
    allow(IdentityConfig.store).to receive(:in_person_completion_survey_delivery_enabled)
      .and_return(true)
  end

  context 'with hybrid document capture' do
    before do
      allow(FeatureManagement).to receive(:doc_capture_polling_enabled?).and_return(true)
      allow(Telephony).to receive(:send_doc_auth_link).and_wrap_original do |impl, config|
        @sms_link = config[:link]
        impl.call(**config)
      end
    end

    it 'resumes desktop session with in-person proofing when current_address_matches_id is true',
       allow_browser_log: true do
      user = nil

      perform_in_browser(:desktop) do
        user = sign_in_and_2fa_user
        complete_doc_auth_steps_before_hybrid_handoff_step
        clear_and_fill_in(:doc_auth_phone, '415-555-0199')
        click_send_link

        expect(page).to have_content(t('doc_auth.headings.text_message'))
      end

      expect(@sms_link).to be_present

      perform_mobile_hybrid_steps
      perform_desktop_hybrid_steps(user)
    end

    it 'resumes desktop session with in-person proofing when current_address_matches_id is false',
       allow_browser_log: true do
      user = nil

      perform_in_browser(:desktop) do
        user = sign_in_and_2fa_user
        complete_doc_auth_steps_before_hybrid_handoff_step
        clear_and_fill_in(:doc_auth_phone, '415-555-0199')
        click_send_link

        expect(page).to have_content(t('doc_auth.headings.text_message'))
      end

      expect(@sms_link).to be_present

      perform_mobile_hybrid_steps
      perform_desktop_hybrid_steps(user, current_address_matches_id: false)
    end

    context 'when the user fails docauth remote in the hybrid flow and begins IPP' do
      before do
        allow(IdentityConfig.store).to receive(:in_person_proofing_opt_in_enabled).and_return(true)

        perform_in_browser(:desktop) do
          visit_idp_from_sp_with_ial2(:oidc, **{ client_id: ipp_service_provider.issuer })
          sign_in_via_branded_page(user)
          complete_doc_auth_steps_before_hybrid_handoff_step

          click_send_link

          expect(page).to have_content(t('doc_auth.headings.text_message'))
        end

        perform_mobile_hybrid_steps
      end

      context 'then the user navigates to the how to verify page and changes from IPP to remote
      verification after returning to desktop' do
        it 'allows the user to successfully complete remote identity verification' do
          perform_in_browser(:desktop) do
            # Change mind and resume remote identity verification
            visit idv_hybrid_handoff_url

            complete_hybrid_handoff_step
            successful_response = instance_double(
              Faraday::Response,
              status: 200,
              body: LexisNexisFixtures.true_id_response_success,
            )
            DocAuth::Mock::DocAuthMockClient.mock_response!(
              method: :get_results,
              response: DocAuth::LexisNexis::Responses::TrueIdResponse.new(
                http_response: successful_response,
                config: DocAuth::LexisNexis::Config.new,
              ),
            )
            complete_choose_id_type_step
            complete_document_capture_step(with_selfie: false)

            complete_remote_idv_from_ssn(user)
          end
        end
      end

      context 'then navigates back to the hybrid handoff page and selects remote verification
      via the hybrid flow' do
        it 'allows the user to successfully complete remote identity verification',
           allow_browser_log: true do
          # click back link while on the state id page
          perform_in_browser(:desktop) do
            visit idv_hybrid_handoff_url
            click_send_link

            expect(page).to(have_content(t('doc_auth.headings.text_message')))

            # The poller only advances the desktop when this endpoint answers 200. Re-sending
            # the link cancelled the IPP enrollment, so it must answer 202 and leave the user
            # on the link sent page rather than moving them to the state id page.
            expect(user.reload.establishing_in_person_enrollment).to be_nil
            expect(link_sent_poll_status).to eq(202)
            expect(page).to(have_content(t('doc_auth.headings.text_message')))
            expect(page).not_to(have_content(t('in_person_proofing.headings.state_id_milestone_2')))
          end
        end
      end
    end

    context 'when polling times out and the user has to click the "Continue" button' do
      before do
        # When polling times out on the client, the "Continue" button is displayed to the user
        # We can simulate that by just completely disabling polling.
        allow(FeatureManagement).to receive(:doc_capture_polling_enabled?).and_return(false)
      end

      it 'redirects the user to the in-person proofing path',
         allow_browser_log: true do
        user = nil
        perform_in_browser(:desktop) do
          user = sign_in_and_2fa_user
          complete_doc_auth_steps_before_hybrid_handoff_step
          clear_and_fill_in(:doc_auth_phone, '415-555-0199')
          click_send_link

          expect(page).to have_content(t('doc_auth.headings.text_message'))
        end

        expect(@sms_link).to be_present

        perform_mobile_hybrid_steps

        perform_in_browser(:desktop) do
          expect(page).to have_current_path(idv_link_sent_path)

          # Click the "Continue" button on the link sent page since we're not polling
          click_idv_continue
        end

        perform_desktop_hybrid_steps(user)
      end
    end
  end
end
