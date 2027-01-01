# frozen_string_literal: true

module NDS
  # NDS versions of the emails in UserMailer. UserMailer.with chooses between them.
  #
  # An email has an NDS version if it has a template in `app/views/nds/user_mailer`. It also needs a
  # method here if its subject or variables are different. Other emails are sent as they are now.
  class UserMailer < ::UserMailer
    default template_path: ['nds/user_mailer', 'user_mailer']

    layout -> { nds_version? ? 'nds/mailer' : 'mailer' }

    # Queued emails name UserMailer, with `nds: true` in their params, so that a server without this
    # class (an older release during a deploy or after a rollback) can still run the job.
    def self.queued_as = ::UserMailer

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

    private

    def nds_version?
      template_exists?(action_name, ['nds/user_mailer'])
    end

    def logo_path
      nds_version? ? 'app/assets/images/email/nds-logo.png' : super
    end
  end
end
