require 'rails_helper'

RSpec.describe UserMailer, type: :mailer do
  describe '#account_recovery_expired' do
    let(:user) { create(:user, :fully_registered) }
    let(:email_address) { user.confirmed_email_addresses.first }
    let(:mail) do
      described_class.with(user: user, email_address: email_address).account_recovery_expired
    end

    before do
      allow(IdentityConfig.store).to receive(:account_recovery_replacement_mfa_window_hours)
        .and_return(24)
    end

    it_behaves_like 'a system email'
    it_behaves_like 'an email that respects user email locale preference'

    it 'explains the recovery expired and how to start again' do
      expect(mail.to).to eq([email_address.email])
      expect(mail.subject).to eq(
        t('user_mailer.account_recovery_expired.subject', app_name: APP_NAME),
      )
      expect(mail.html_part.body).to have_content(
        t(
          'user_mailer.account_recovery_expired.intro',
          app_name: APP_NAME,
          interval: WaitPeriodFormatter.call(24.hours),
        ),
      )
      expect(mail.html_part.body).to have_content(
        t('user_mailer.account_recovery_expired.details'),
      )
      expect(mail.html_part.body).to have_link(
        t('user_mailer.account_recovery_expired.sign_in_link_text', app_name: APP_NAME),
        href: new_user_session_url,
      )
      expect(mail.html_part.body).to have_link(
        t('user_mailer.contact_link_text'), href: MarketingSite.contact_url
      )
    end
  end
end
