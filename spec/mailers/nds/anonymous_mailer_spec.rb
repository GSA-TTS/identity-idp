require 'rails_helper'

RSpec.describe NDS::AnonymousMailer, type: :mailer do
  let(:request_id) { SecureRandom.uuid }

  subject(:mail) do
    AnonymousMailer.with(email: 'email@example.com').password_reset_missing_user(request_id:)
  end

  it 'is not used in the legacy UI' do
    expect(mail.subject).to eq(t('anonymous_mailer.password_reset_missing_user.subject'))
    expect(mail.html_part.body).not_to have_css('.email-shell')
  end

  context 'in the NDS UI' do
    before { Current.nds_layout_check = -> { true } }

    it_behaves_like 'a system email', synchronous_only: true

    it 'explains the problem in the subject and heading' do
      heading = t('nds.anonymous_mailer.password_reset_missing_user.subject', app_name: APP_NAME)

      expect(mail.subject).to eq(heading)
      expect(mail.html_part.body).to have_css('.email-shell h1', text: heading)
    end

    it 'links to sign in and to create an account, maintaining the request id' do
      expect(mail.html_part.body).to have_link(
        t('nds.anonymous_mailer.password_reset_missing_user.try_different_email'),
        href: new_user_session_url(request_id:),
      )
      expect(mail.html_part.body).to have_link(href: sign_up_register_url(request_id:))
    end

    context 'when the request is in another language' do
      let(:locale) { :es }

      it 'links to pages in the same language as the email' do
        I18n.with_locale(locale) do
          expect(mail.html_part.body).to have_link(
            t('nds.anonymous_mailer.password_reset_missing_user.try_different_email'),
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
