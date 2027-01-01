module NDS
  # The previews in UserMailerPreview, with the NDS versions of the emails
  class UserMailerPreview < ::UserMailerPreview
    class << self
      # Rails only lists the previews that a class defines itself
      def emails
        superclass.emails
      end

      def call(...)
        Current.set(nds_layout_check: -> { true }) { super }
      end
    end

    def mfa_added
      UserMailer.with(user: user, email_address: email_address_record).mfa_added(
        subject: I18n.t(
          'nds.user_mailer.multi_factor_authentication.webauthn_platform_added',
          locale: params[:locale],
        ),
        disavowal_token: SecureRandom.hex,
      )
    end

    def mfa_deleted
      UserMailer.with(user: user, email_address: email_address_record).mfa_deleted(
        subject: I18n.t(
          'nds.user_mailer.multi_factor_authentication.webauthn_platform_deleted',
          locale: params[:locale],
        ),
        disavowal_token: SecureRandom.hex,
      )
    end
  end
end
