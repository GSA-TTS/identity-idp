# frozen_string_literal: true

module NDS
  # NDS versions of the emails in UserMailer. UserMailer.with chooses between them.
  #
  # An email has an NDS version if it has a template in `app/views/nds/user_mailer`. It also needs a
  # method here if its subject or variables are different. Other emails are sent as they are now.
  class UserMailer < ::UserMailer
    default template_path: ['nds/user_mailer', 'user_mailer']

    layout -> { nds_version? ? 'nds/mailer' : 'mailer' }

    def email_confirmation_instructions(token, request_id:)
      with_user_locale(user) do
        presenter = ConfirmationEmailPresenter.new(user, view_context)
        @first_sentence = presenter.nds_first_sentence
        @confirmation_period = presenter.confirmation_period
        @request_id = request_id
        @locale = locale_url_param
        @token = token
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.email_confirmation_instructions.subject'),
        )
      end
    end

    def signup_with_your_email(request_id:)
      with_user_locale(user) do
        @root_url = root_url(locale: locale_url_param, request_id: request_id)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.signup_with_your_email.heading', app_name: APP_NAME),
        )
      end
    end

    def reset_password_instructions(token:, request_id:)
      with_user_locale(user) do
        @locale = locale_url_param
        @token = token
        @request_id = request_id
        @gpo_verification_pending_profile = user.gpo_verification_pending_profile?
        @hide_title = @gpo_verification_pending_profile
        mail(
          to: email_address.email,
          subject: t(
            'nds.user_mailer.reset_password_instructions.subject',
            app_name: APP_NAME,
          ),
        )
      end
    end

    def password_changed(disavowal_token:)
      with_user_locale(user) do
        @disavowal_token = disavowal_token
        mail(to: email_address.email, subject: t('nds.user_mailer.password_changed.subject'))
      end
    end

    def personal_key_sign_in(disavowal_token:)
      with_user_locale(user) do
        @disavowal_token = disavowal_token
        mail(to: email_address.email, subject: t('nds.user_mailer.personal_key_sign_in.subject'))
      end
    end

    # @param [Array<Hash>] events Array of sign-in Event records (event types "sign_in_before_2fa",
    # "sign_in_after_2fa", "sign_in_unsuccessful_2fa")
    # @param [String] disavowal_token Token to generate URL for disavowing event
    def new_device_sign_in_after_2fa(events:, disavowal_token:)
      with_user_locale(user) do
        @events = events
        @disavowal_token = disavowal_token

        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.new_device_sign_in_after_2fa.subject', app_name: APP_NAME),
        )
      end
    end

    # @param [Array<Hash>] events Array of sign-in Event records (event types "sign_in_before_2fa",
    # "sign_in_after_2fa", "sign_in_unsuccessful_2fa")
    # @param [String] disavowal_token Token to generate URL for disavowing event
    def new_device_sign_in_before_2fa(events:, disavowal_token:)
      with_user_locale(user) do
        @events = events
        @disavowal_token = disavowal_token
        @failed_times = events.count { |event| event.event_type == 'sign_in_unsuccessful_2fa' }

        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.new_device_sign_in_before_2fa.subject', app_name: APP_NAME),
        )
      end
    end

    def personal_key_regenerated
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.personal_key_regenerated.subject'),
        )
      end
    end

    def account_recovery_cancelled
      with_user_locale(user) do
        @header = t('nds.user_mailer.account_recovery_cancelled.subject', app_name: APP_NAME)
        mail(to: email_address.email, subject: @header)
      end
    end

    def account_recovery_request
      with_user_locale(user) do
        @waiting_period_interval = account_recovery_wait_period_interval
        @header = t('nds.user_mailer.account_recovery_request.header', app_name: APP_NAME)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_recovery_request.subject', app_name: APP_NAME),
        )
      end
    end

    # @param token [String] raw single-use recovery link token
    def account_recovery_granted(token:)
      with_user_locale(user) do
        @token = token
        @token_valid_period = account_recovery_token_valid_period
        @header = t('nds.user_mailer.account_recovery_granted.header', app_name: APP_NAME)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_recovery_granted.subject', app_name: APP_NAME),
        )
      end
    end

    def account_reset_request(account_reset)
      with_user_locale(user) do
        @token = account_reset&.request_token
        @account_reset_deletion_period_interval = account_reset_deletion_period_interval(user)
        @header = t('nds.user_mailer.account_reset_request.header', app_name: APP_NAME)
        @account_reset_token_valid_period = account_reset_token_valid_period
        mail(
          to: email_address.email,
          subject: t('user_mailer.account_reset_request.subject', app_name: APP_NAME),
        )
      end
    end

    def account_reset_granted(account_reset)
      with_user_locale(user) do
        @token = account_reset&.request_token
        @granted_token = account_reset&.granted_token
        @account_reset_deletion_period_interval = account_reset_deletion_period_interval(user)
        @account_reset_token_valid_period = account_reset_token_valid_period
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_reset_granted.subject', app_name: APP_NAME),
        )
      end
    end

    def account_reset_cancel
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_reset_cancel.subject', app_name: APP_NAME),
        )
      end
    end

    def please_reset_password
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.please_reset_password.subject', app_name: APP_NAME),
        )
      end
    end

    def add_email(token:, request_id:, from_select_email_flow: nil)
      with_user_locale(user) do
        presenter = ConfirmationEmailPresenter.new(user, view_context)
        @confirmation_period = presenter.confirmation_period
        @add_email_url = add_email_confirmation_url(
          confirmation_token: token,
          from_select_email_flow:,
          locale: locale_url_param,
          request_id:,
        )
        mail(to: email_address.email, subject: t('nds.user_mailer.add_email.subject'))
      end
    end

    def email_added
      with_user_locale(user) do
        mail(to: email_address.email, subject: t('nds.user_mailer.email_added.subject'))
      end
    end

    def email_deleted
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.email_deleted.subject', app_name: APP_NAME),
        )
      end
    end

    def add_email_associated_with_another_account
      with_user_locale(user) do
        @root_url = root_url(locale: locale_url_param)
        mail(
          to: email_address.email,
          subject: t(
            'nds.user_mailer.add_email_associated_with_another_account.heading',
            app_name: APP_NAME,
          ),
        )
      end
    end

    def account_verified(profile:)
      with_user_locale(user) do
        @presenter = Idv::AccountVerifiedEmailPresenter.new(profile:, url_options:)
        @hide_title = true
        @date = I18n.l(profile.verified_at, format: :event_date)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_verified.subject', app_name: APP_NAME),
        )
      end
    end

    def idv_please_call(**)
      with_user_locale(user) do
        date = I18n.l(14.days.from_now, format: I18n.t('nds.mailer.full_date'))
        @header = t('nds.user_mailer.idv_please_call.header', app_name: APP_NAME, date:)

        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.idv_please_call.subject', app_name: APP_NAME, date:),
          template_name: 'idv_please_call',
        )
      end
    end

    def dupe_profile_created(agency_name: nil)
      @service_provider_or_app_name = agency_name || APP_NAME
      with_user_locale(user) do
        @root_url = root_url(locale: locale_url_param)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.dupe_profile.created.heading', app_name: APP_NAME),
        )
      end
    end

    def dupe_profile_sign_in_attempted(agency_name: nil)
      @service_provider_or_app_name = agency_name || APP_NAME
      with_user_locale(user) do
        @root_url = root_url(locale: locale_url_param)
        mail(to: email_address.email, subject: t('nds.user_mailer.dupe_profile.sign_in.heading'))
      end
    end

    def dupe_profile_account_review_complete_success(agency_name: nil)
      @service_provider_or_app_name = agency_name || APP_NAME

      with_user_locale(user) do
        @root_url = root_url(locale: locale_url_param)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.dupe_profile.review_complete.success_heading'),
        )
      end
    end

    def dupe_profile_account_review_complete_unable(agency_name: nil)
      @service_provider_or_app_name = agency_name || APP_NAME
      with_user_locale(user) do
        @root_url = root_url(locale: locale_url_param)
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.dupe_profile.review_complete.unable_heading'),
        )
      end
    end

    def in_person_completion_survey
      with_user_locale(user) do
        @header = t('nds.user_mailer.in_person_completion_survey.header')
        @privacy_url = MarketingSite.security_and_privacy_practices_url
        if locale == :en
          @survey_url = IdentityConfig.store.in_person_opt_in_available_completion_survey_url
        else
          @survey_url = IdentityConfig.store.in_person_completion_survey_url
        end

        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.in_person_completion_survey.subject', app_name: APP_NAME),
        )
      end
    end

    def in_person_deadline_passed(enrollment:, visited_location_name: nil)
      with_user_locale(user) do
        @header = t('nds.user_mailer.in_person_deadline_passed.header')
        @presenter = Idv::InPerson::VerificationResultsEmailPresenter.new(
          enrollment: enrollment,
          url_options: url_options,
          visited_location_name: visited_location_name,
        )
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.in_person_deadline_passed.subject', app_name: APP_NAME),
        )
      end
    end

    def in_person_ready_to_verify(enrollment:)
      attachments.inline['barcode.png'] = BarcodeOutputter.new(
        code: enrollment.enrollment_code,
      ).image_data

      with_user_locale(user) do
        @presenter = Idv::InPerson::ReadyToVerifyPresenter.new(
          enrollment: enrollment,
          barcode_image_url: attachments['barcode.png'].url,
        )
        @hide_title = @presenter.outage_message_enabled?

        if @presenter.enhanced_ipp?
          @header = t('nds.user_mailer.in_person_ready_to_verify.heading')
        elsif @presenter.enrolled_with_passport_book?
          @header = t('nds.user_mailer.in_person_ready_to_verify.passport_heading')
        else
          @header = t('nds.user_mailer.in_person_ready_to_verify.id_heading')
        end

        mail(
          to: email_address.email,
          subject: t(
            'nds.user_mailer.in_person_ready_to_verify.subject',
            deadline: @presenter.formatted_due_date,
          ),
        )
      end
    end

    def in_person_ready_to_verify_reminder(enrollment:)
      attachments.inline['barcode.png'] = BarcodeOutputter.new(
        code: enrollment.enrollment_code,
      ).image_data

      with_user_locale(user) do
        @presenter = Idv::InPerson::ReadyToVerifyPresenter.new(
          enrollment: enrollment,
          barcode_image_url: attachments['barcode.png'].url,
        )
        @hide_title = @presenter.outage_message_enabled?
        @header = t(
          'nds.user_mailer.in_person_ready_to_verify_reminder.heading',
          count: @presenter.days_remaining,
        )

        mail(
          to: email_address.email,
          subject: t(
            'nds.user_mailer.in_person_ready_to_verify_reminder.subject',
            deadline: @presenter.formatted_due_date,
          ),
        )
      end
    end

    def in_person_verified(enrollment:, visited_location_name: nil)
      with_user_locale(user) do
        @hide_title = true
        @presenter = Idv::InPerson::VerificationResultsEmailPresenter.new(
          enrollment: enrollment,
          url_options: url_options,
          visited_location_name: visited_location_name,
        )
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.in_person_verified.subject', app_name: APP_NAME),
        )
      end
    end

    def in_person_failed(enrollment:, visited_location_name: nil)
      with_user_locale(user) do
        @presenter = Idv::InPerson::VerificationResultsEmailPresenter.new(
          enrollment: enrollment,
          url_options: url_options,
          visited_location_name: visited_location_name,
        )
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.in_person_failed.subject', app_name: APP_NAME),
        )
      end
    end

    def in_person_failed_fraud(enrollment:, visited_location_name: nil)
      with_user_locale(user) do
        @presenter = Idv::InPerson::VerificationResultsEmailPresenter.new(
          enrollment: enrollment,
          url_options: url_options,
          visited_location_name: visited_location_name,
        )
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.in_person_failed_suspected_fraud.subject'),
        )
      end
    end

    def account_connected_to_sp(sp_name:, disavowal_token:)
      with_user_locale(user) do
        @connected_sp_name = sp_name
        @disavowal_token = disavowal_token
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_connected_to_sp.subject', sp_name:),
        )
      end
    end

    def account_disconnected_from_sp(sp_name:, disavowal_token:)
      with_user_locale(user) do
        @connected_sp_name = sp_name
        @disavowal_token = disavowal_token
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.account_disconnected_from_sp.subject', sp_name:),
        )
      end
    end

    def suspended_create_account
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.suspended_create_account.subject'),
        )
      end
    end

    def verify_by_mail_reminder
      with_user_locale(user) do
        @gpo_verification_pending_at = I18n.l(
          user.gpo_verification_pending_profile.gpo_verification_pending_at,
          format: :event_date,
        )
        mail(to: email_address.email, subject: t('nds.user_mailer.letter_reminder_14_days.subject'))
      end
    end

    def suspension_confirmed
      with_user_locale(user) do
        mail(to: email_address.email, subject: t('nds.user_mailer.suspension_confirmed.subject'))
      end
    end

    def mfa_added(subject:, disavowal_token:)
      @header = subject
      @disavowal_token = disavowal_token
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t(
            'nds.user_mailer.multi_factor_authentication.added_subject',
            app_name: APP_NAME,
          ),
        )
      end
    end

    def mfa_deleted(subject:, disavowal_token:)
      @header = subject
      @disavowal_token = disavowal_token
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t(
            'nds.user_mailer.multi_factor_authentication.removed_subject',
            app_name: APP_NAME,
          ),
        )
      end
    end

    def device_profiling_error_cleared
      with_user_locale(user) do
        mail(
          to: email_address.email,
          subject: t('nds.user_mailer.device_profiling_error_cleared.subject'),
        )
      end
    end

    private

    def nds_version?
      template_exists?(action_name, ['nds/user_mailer'])
    end

    def logo_path
      nds_version? ? 'app/assets/images/email/nds-logo.png' : super
    end
  end
end
