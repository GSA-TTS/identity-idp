require 'rails_helper'

RSpec.feature 'idv phone step', :js, :skip_earlier_idv_steps do
  include IdvStepHelper
  include IdvHelper
  include AbTestsHelper

  let(:user) { user_with_2fa }
  let(:gpo_enabled) { true }

  before do
    allow(IdentityConfig.store).to receive(:idv_gpo_verification_enabled).and_return(gpo_enabled)
  end

  context "when the user's information cannot be verified" do
    before do
      start_idv_from_sp
      complete_idv_steps_before_phone_step(user)
      fill_out_phone_form_fail
    end

    it 'reports the number the user entered' do
      click_idv_send_security_code

      expect(page).to have_content(t('idv.failure.phone.warning.heading'))
      expect(page).to have_content('+1 703-555-5555')
    end

    context 'when user phone has been manually reviewed' do
      let(:manually_reviewed_phone_users) { Idv::ManuallyReviewedPhoneUserSet.new }
      before do
        manually_reviewed_phone_users.add_user!(user_uuid: user.uuid)
      end

      after do
        manually_reviewed_phone_users.remove_user!(user_uuid: user.uuid)
      end

      context 'manual review is expired' do
        it 'fails phone check' do
          click_idv_otp_delivery_method_sms
          click_idv_send_security_code

          click_on t('idv.failure.phone.warning.try_again_button')
          expect(page).to have_current_path(idv_phone_path)
        end
      end

      context 'manual review is not expired' do
        before do
          allow(IdentityConfig.store)
            .to receive(:idv_phone_confirmation_manual_review_validity_hours).and_return(1)
        end

        it 'proceeds to OTP page' do
          click_idv_otp_delivery_method_sms
          click_idv_send_security_code

          expect(page).to have_current_path(idv_otp_verification_path)
          expect(page).to have_content(t('titles.idv.enter_one_time_code'))
          expect(page).to have_content('+1 703-555-5555')
        end
      end
    end

    context 'resubmission after number failed verification' do
      it 'phone field is empty after invalid submission' do
        phone_field = find_field(t('two_factor_authentication.phone_label'))
        expect(phone_field.value).not_to be_empty

        click_idv_send_security_code
        click_on t('idv.failure.phone.warning.try_again_button')

        expect(page).to have_current_path(idv_phone_path)

        phone_field = find_field(t('two_factor_authentication.phone_label'))
        expect(phone_field.value).to be_empty
      end

      it 'succeeds to otp verification with valid number resubmission' do
        click_idv_send_security_code
        click_on t('idv.failure.phone.warning.try_again_button')

        expect(page).to have_current_path(idv_phone_path)

        fill_out_phone_form_ok
        click_idv_send_security_code
        expect(page).to have_current_path(idv_otp_verification_path)
      end

      context 'displays alert message if same number is resubmitted' do
        context 'gpo verification is enabled' do
          it 'includes verify link' do
            click_idv_send_security_code
            click_on t('idv.failure.phone.warning.try_again_button')

            expect(page).to have_current_path(idv_phone_path)

            fill_out_phone_form_fail

            expect(page).to have_content(t('idv.messages.phone.failed_number.alert_text'))

            expect(page).to have_content(
              strip_tags(
                t(
                  'idv.messages.phone.failed_number.gpo_alert_html',
                  link_html: t('idv.messages.phone.failed_number.gpo_verify_link'),
                ),
              ),
            )

            click_idv_send_security_code
            click_on t('idv.failure.phone.warning.try_again_button')

            expect(page).to have_current_path(idv_phone_path)
          end
        end

        context 'gpo verification is disabled' do
          before do
            allow(IdentityConfig.store).to receive(:idv_gpo_verification_enabled).and_return(false)
          end

          it 'does not display verify link' do
            click_idv_send_security_code
            click_on t('idv.failure.phone.warning.try_again_button')

            expect(page).to have_current_path(idv_phone_path)

            fill_out_phone_form_fail

            expect(page).to have_content(t('idv.messages.phone.failed_number.alert_text'))
            expect(page).not_to have_content(
              strip_tags(
                t(
                  'idv.messages.phone.failed_number.gpo_alert_html',
                  link_html: t('idv.messages.phone.failed_number.gpo_verify_link'),
                ),
              ),
            )
            expect(page).to have_content(
              strip_tags(
                t('idv.messages.phone.failed_number.try_again_html'),
              ),
            )

            click_idv_send_security_code
            click_on t('idv.failure.phone.warning.try_again_button')

            expect(page).to have_current_path(idv_phone_path)
          end
        end
      end
    end

    context 'phone number submission times out' do
      it 'does not display failed alert message' do
        timeout_phone_number = '7035555888'
        start_idv_from_sp
        complete_idv_steps_before_phone_step
        fill_out_phone_form_ok(timeout_phone_number)
        click_idv_send_security_code
        click_on t('idv.failure.button.warning')

        expect(page).to have_current_path(idv_phone_path)

        fill_out_phone_form_ok(timeout_phone_number)

        expect(page).not_to have_content(t('idv.messages.phone.failed_number.alert_text'))

        click_idv_send_security_code
        click_on t('idv.failure.button.warning')

        expect(page).to have_current_path(idv_phone_path)
      end
    end

    it 'goes to the cancel page when cancel link is clicked' do
      # manual reviews are possible
      allow(IdentityConfig.store)
        .to receive(:idv_phone_confirmation_manual_review_validity_hours).and_return(1)

      start_idv_from_sp
      complete_idv_steps_before_phone_step
      fill_out_phone_form_fail
      click_idv_send_security_code
      expect(page).to have_content(t('idv.failure.phone.warning.heading'))
      click_on t('links.cancel')

      expect(page).to have_current_path(idv_cancel_path(step: 'phone'))
    end

    it 'links to verify by mail, from which user can return back to the warning screen' do
      start_idv_from_sp
      complete_idv_steps_before_phone_step
      fill_out_phone_form_fail
      click_idv_send_security_code

      expect(page).to have_content(t('idv.failure.phone.warning.heading'))

      click_on t('idv.failure.phone.warning.gpo.button')
      expect(page).to have_content(t('idv.titles.mail.verify'))

      click_doc_auth_back_link
      expect(page).to have_content(t('idv.failure.phone.warning.heading'))
    end

    it 'does not render the link to proof by mail if proofing by mail is disabled' do
      allow(FeatureManagement).to receive(:gpo_verification_enabled?).and_return(false)

      start_idv_from_sp
      complete_idv_steps_before_phone_step

      4.times do
        fill_out_phone_form_fail
        click_idv_send_security_code

        expect(page).to have_content(t('idv.failure.phone.warning.heading'))
        expect(page).to_not have_content(t('idv.troubleshooting.options.verify_by_mail'))

        click_on t('idv.failure.phone.warning.try_again_button')
      end

      fill_out_phone_form_fail
      click_idv_send_security_code

      expect(page).to have_content(t('idv.troubleshooting.headings.need_assistance'))
      expect(page).to_not have_content(t('idv.troubleshooting.options.verify_by_mail'))
    end
  end
end
