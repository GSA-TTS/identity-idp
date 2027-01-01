require 'rails_helper'

RSpec.describe AnonymousMailer, type: :mailer do
  let(:email) { 'email@example.com' }
  let(:request_id) { SecureRandom.uuid }

  describe '#password_reset_missing_user' do
    subject(:mail) { AnonymousMailer.with(email:).password_reset_missing_user(request_id:) }

    it_behaves_like 'a system email', synchronous_only: true

    it 'links to pages in English' do
      expect(mail.html_part.body).to have_link(
        t('anonymous_mailer.password_reset_missing_user.try_different_email'),
        href: new_user_session_url(request_id:),
      )
      expect(mail.html_part.body).to have_link(
        t('anonymous_mailer.password_reset_missing_user.create_new_account'),
        href: sign_up_register_url(request_id:),
      )
    end

    context 'when the request is in another language' do
      let(:locale) { :es }

      it 'links to pages in the same language as the email' do
        I18n.with_locale(locale) do
          expect(mail.subject).to eq(t('anonymous_mailer.password_reset_missing_user.subject'))
          expect(mail.html_part.body).to have_link(
            t('anonymous_mailer.password_reset_missing_user.try_different_email'),
            href: new_user_session_url(request_id:, locale:),
          )
          expect(mail.html_part.body).to have_link(
            t('anonymous_mailer.password_reset_missing_user.create_new_account'),
            href: sign_up_register_url(request_id:, locale:),
          )
        end
      end
    end
  end
end
