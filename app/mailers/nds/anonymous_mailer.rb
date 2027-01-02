# frozen_string_literal: true

module NDS
  # NDS versions of the emails in AnonymousMailer, which chooses between them.
  class AnonymousMailer < ::AnonymousMailer
    layout 'nds/mailer'

    def password_reset_missing_user(request_id:)
      @request_id = request_id
      @locale = locale_url_param

      mail(
        to: email,
        subject: t(
          'nds.anonymous_mailer.password_reset_missing_user.subject',
          app_name: APP_NAME,
        ),
      )
    end

    private

    def logo_path
      'app/assets/images/email/nds-logo.png'
    end
  end
end
