require 'rails_helper'

RSpec.describe NDS::UserMailer, type: :mailer do
  include ActionView::Helpers::UrlHelper

  let(:user) { create(:user) }
  let(:email_address) { user.email_addresses.first }

  context 'with an email that has no NDS version' do
    let(:mail) do
      NDS::UserMailer.with(user:, email_address:)
        .agent_proofing_failure(visited_at: '2026-03-18T12:00:00-04:00')
    end

    it 'sends the current version' do
      expect(mail.html_part.body).not_to have_css('.email-shell')
      expect(mail.html_part.body)
        .to have_content(t('user_mailer.agent_proofing_failure.header'))
      expect(mail.attachments['logo.png'].body.decoded)
        .to eq(Rails.root.join('app/assets/images/email/logo.png').binread)
    end
  end

  describe '#reset_password_instructions' do
    let(:token) { SecureRandom.hex }
    let(:request_id) { SecureRandom.uuid }
    let(:mail) do
      NDS::UserMailer.with(
        user: user,
        email_address: email_address,
      ).reset_password_instructions(token:, request_id:)
    end
    let(:locale) { 'es' }

    before do
      I18n.locale = locale
    end

    it_behaves_like 'a system email'
    it_behaves_like 'an email that respects user email locale preference'

    shared_examples 'reset instructions' do
      it 'preserves the warning and links to the Help Center in the body' do
        body = mail.html_part.body
        expect(body).to have_content(t('nds.user_mailer.reset_password_instructions.ignore'))
        expect(body).to have_css("p a[href='#{MarketingSite.help_url}']")
        expect(body).to have_content(
          strip_tags(
            t(
              'nds.user_mailer.reset_password_instructions.warning_html',
              url: MarketingSite.help_url, app_name: APP_NAME,
            ),
          ),
        )
      end
    end

    context 'when the user has gpo verfication pending' do
      let(:user) { create(:user, :with_pending_gpo_profile) }

      it 'sends to the current email address' do
        expect(mail.to).to eq [email_address.email]
      end

      it 'renders the subject' do
        expect(mail.subject).to eq t(
          'nds.user_mailer.reset_password_instructions.subject',
          app_name: APP_NAME,
        )
      end

      it 'renders the gpo warning alert' do
        expect(mail.html_part.body).to have_content(
          t('nds.user_mailer.reset_password_instructions.gpo_letter_description'),
        )
      end

      it_behaves_like 'reset instructions'

      it 'renders the reset password button' do
        expect(mail.html_part.body).to have_link(
          t('nds.user_mailer.reset_password_instructions.link_text'),
          href: edit_user_password_url(
            reset_password_token: token,
            locale: locale,
            request_id: request_id,
          ),
        )
      end
    end

    context 'when the user has in person verfication pending' do
      let(:user) { create(:user, :with_pending_in_person_enrollment) }

      it 'sends to the current email address' do
        expect(mail.to).to eq [email_address.email]
      end

      it 'renders the subject' do
        expect(mail.subject).to eq t(
          'nds.user_mailer.reset_password_instructions.subject',
          app_name: APP_NAME,
        )
      end

      it 'does not render the gpo warning alert' do
        expect(mail.html_part.body).not_to have_content(
          t('nds.user_mailer.reset_password_instructions.gpo_letter_description'),
        )
      end

      it_behaves_like 'reset instructions'

      it 'renders the reset password button' do
        expect(mail.html_part.body).to have_link(
          t('nds.user_mailer.reset_password_instructions.link_text'),
          href: edit_user_password_url(
            reset_password_token: token,
            locale: locale,
            request_id: request_id,
          ),
        )
      end
    end

    context 'when the user does not have any verification pending' do
      it 'sends to the current email address' do
        expect(mail.to).to eq [email_address.email]
      end

      it 'renders the subject' do
        expect(mail.subject).to eq t(
          'nds.user_mailer.reset_password_instructions.subject',
          app_name: APP_NAME,
        )
      end

      it 'does not render the gpo warning alert' do
        expect(mail.html_part.body).not_to have_content(
          t('nds.user_mailer.reset_password_instructions.gpo_letter_description'),
        )
      end

      it_behaves_like 'reset instructions'

      it 'renders the reset password button' do
        expect(mail.html_part.body).to have_link(
          t('nds.user_mailer.reset_password_instructions.link_text'),
          href: edit_user_password_url(
            reset_password_token: token,
            locale: locale,
            request_id: request_id,
          ),
        )
      end
    end
  end

  describe '#email_confirmation_instructions' do
    let(:request_id) { '1234-abcd' }
    let(:token) { 'asdf123' }

    let(:mail) do
      NDS::UserMailer.with(user: user, email_address: user.email_addresses.first)
        .email_confirmation_instructions(
          token,
          request_id: request_id,
        )
    end

    it_behaves_like 'a system email'
    it_behaves_like 'an email that respects user email locale preference'
  end

  describe '#signup_with_your_email' do
    let(:request_id) { '1234-abcd' }
    let(:mail) do
      NDS::UserMailer.with(user: user, email_address: user.email_addresses.first)
        .signup_with_your_email(request_id: request_id)
    end

    it_behaves_like 'a system email'
    it_behaves_like 'an email that respects user email locale preference'

    it 'sends to the current email' do
      expect(mail.to).to eq [user.email]
    end

    it 'renders the subject' do
      expect(mail.subject)
        .to eq t('nds.user_mailer.signup_with_your_email.heading', app_name: APP_NAME)
    end

    it 'renders the body' do
      expect(mail.html_part.body).to have_content(
        I18n.t(
          'nds.user_mailer.signup_with_your_email.intro_html',
          app_name_html: APP_NAME,
        ),
      )
      expect_email_body_to_have_help_and_contact_links
    end

    context 'in a non-default locale' do
      before { I18n.locale = :fr }

      it 'links to the correct locale' do
        expect(mail.html_part.body).to include(root_url(locale: :fr))
      end
    end
  end

  def expect_email_body_to_have_help_and_contact_links
    expect(mail.html_part.body).to have_link(
      t('nds.user_mailer.help_link_text', app_name: APP_NAME), href: MarketingSite.help_url
    )
    expect(mail.html_part.body).to have_link(
      t('user_mailer.contact_link_text'), href: MarketingSite.contact_url
    )
  end
end
