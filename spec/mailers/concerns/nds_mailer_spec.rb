require 'rails_helper'

RSpec.describe NDSMailer, type: :mailer do
  let(:user) { create(:user, :fully_registered) }
  let(:email_address) { user.email_addresses.first }
  let(:nds_layout) { true }
  let(:user_mailer) { UserMailer.with(user:, email_address:) }
  let(:reset_email) { user_mailer.reset_password_instructions(token: 'abc', request_id: nil) }
  let(:confirmation_email) { user_mailer.email_confirmation_instructions('abc', request_id: nil) }
  let(:email_without_nds_version) { user_mailer.password_changed(disavowal_token: 'abc') }

  before { Current.nds_layout_check = -> { nds_layout } }
  after { Current.reset }

  def nds_email?(mail)
    mail.html_part.body.to_s.include?('email-shell')
  end

  context 'when the request uses the NDS UI' do
    it 'sends the NDS version of the reset password email' do
      expect(nds_email?(reset_email)).to eq(true)
      expect(reset_email.subject)
        .to eq(t('nds.user_mailer.reset_password_instructions.subject', app_name: APP_NAME))
      expect(reset_email.html_part.body).to have_link(
        t('nds.user_mailer.reset_password_instructions.link_text'),
        href: edit_user_password_url(reset_password_token: 'abc'),
      )
      expect(reset_email.html_part.body)
        .to have_content(t('nds.user_mailer.reset_password_instructions.ignore'))
    end

    it 'sends the NDS version of the email confirmation email' do
      expect(nds_email?(confirmation_email)).to eq(true)
      expect(confirmation_email.subject)
        .to eq(t('nds.user_mailer.email_confirmation_instructions.subject'))
      expect(confirmation_email.html_part.body).to have_link(
        t('nds.user_mailer.email_confirmation_instructions.link_text'),
        href: sign_up_create_email_confirmation_url(confirmation_token: 'abc'),
      )
    end

    it 'attaches the NDS logo' do
      expect(reset_email.attachments['logo.png'].body.decoded)
        .to eq(Rails.root.join('app/assets/images/email/nds-logo.png').binread)
    end

    it 'warns a user who is waiting for a letter' do
      user = create(:user, :with_pending_gpo_profile)
      mail = UserMailer.with(user:, email_address: user.email_addresses.first)
        .reset_password_instructions(token: 'abc', request_id: nil)

      expect(mail.html_part.body).to have_css(
        '.usa-alert--warning',
        text: t('nds.user_mailer.reset_password_instructions.gpo_letter_header'),
      )
      expect(mail.html_part.body).to have_css('h1', count: 1)
    end

    it 'sends the legacy version of an email that has no NDS version' do
      expect(nds_email?(email_without_nds_version)).to eq(false)
      expect(email_without_nds_version.subject).to eq(t('devise.mailer.password_updated.subject'))
      expect(email_without_nds_version.attachments['logo.png'].body.decoded)
        .to eq(Rails.root.join('app/assets/images/email/logo.png').binread)
    end

    it 'keeps the choice when the email is delivered asynchronously' do
      allow(IdentityConfig.store).to receive(:deliver_mail_async).and_return(true)
      ActiveJob::Base.queue_adapter = :test
      reset_email.deliver_now_or_later
      Current.reset

      ActiveJob::Base.execute(ActiveJob::Base.queue_adapter.enqueued_jobs.last)

      expect(nds_email?(ActionMailer::Base.deliveries.last)).to eq(true)
    end
  end

  context 'when the request uses the legacy UI' do
    let(:nds_layout) { false }

    it 'sends the legacy version' do
      expect(nds_email?(reset_email)).to eq(false)
      expect(reset_email.subject)
        .to eq(t('user_mailer.reset_password_instructions.subject', app_name: APP_NAME))
      expect(nds_email?(confirmation_email)).to eq(false)
    end
  end

  context 'outside of a request' do
    before { Current.reset }

    it 'sends the legacy version' do
      expect(nds_email?(reset_email)).to eq(false)
    end
  end
end
