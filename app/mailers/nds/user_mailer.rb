# frozen_string_literal: true

module NDS
  # NDS versions of the emails in UserMailer. UserMailer.with chooses between them.
  #
  # An email has an NDS version if it has a template in `app/views/nds/user_mailer`. It also needs a
  # method here if its subject or variables are different. Other emails are sent as they are now.
  class UserMailer < ::UserMailer
    default template_path: ['nds/user_mailer', 'user_mailer']

    layout -> { nds_version? ? 'nds/mailer' : 'mailer' }

    private

    def nds_version?
      template_exists?(action_name, ['nds/user_mailer'])
    end

    def logo_path
      nds_version? ? 'app/assets/images/email/nds-logo.png' : super
    end
  end
end
