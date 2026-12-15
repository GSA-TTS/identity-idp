require 'rails_helper'

RSpec.describe 'layouts/mailer.html.erb' do
  let(:user) { build_stubbed(:user) }

  context 'email_added emails' do
    before do
      @mail = UserMailer.with(user: user, email_address: user.email_addresses.first).email_added
      allow(view).to receive(:message).and_return(@mail)
      allow(view).to receive(:attachments).and_return(@mail.attachments)

      render
    end

    it 'includes the message subject as the title' do
      expect(rendered).to have_title @mail.subject
    end

    it 'includes the app logo' do
      expect(rendered).to have_css("img[src*='.mail']")
    end

    it 'includes alt text for app logo that reads Login.gov logo' do
      expect(rendered).to have_css("img[alt='#{t('mailer.logo', app_name: APP_NAME)}']")
    end

    it 'includes the message subject in the body' do
      expect(rendered).to have_content @mail.subject
    end

    it 'identifies GSA and links only to the Help Center in the footer' do
      footer = Capybara.string(rendered).find('.email-footer__copy')
      expect(footer).to have_text(
        t('mailer.official_communication', agency: t('shared.footer_lite.gsa')),
      )
      expect(footer).to have_link(t('mailer.help_link'), href: MarketingSite.help_url)
      expect(footer).to have_css('a', count: 1)
    end
  end

  context 'in-person proofing' do
    let(:user) { create(:user, :with_pending_in_person_enrollment) }
    let(:sp_name) { 'Friendly Service Provider' }
    let(:service_provider) do
      create(:service_provider, logo: logo, friendly_name: sp_name)
    end
    let(:enrollment) { create(:in_person_enrollment, :pending, service_provider: service_provider) }

    context 'ready to verify emails' do
      before do
        @mail = UserMailer.with(
          user: user,
          email_address: user.email_addresses.first,
        ).in_person_ready_to_verify(enrollment:)
        allow(view).to receive(:message).and_return(@mail)
        allow(view).to receive(:attachments).and_return(@mail.attachments)
        @sp_name = sp_name
        @logo_url = logo_url

        render
      end

      it_behaves_like 'a barcode email'
    end

    context 'ready to verify reminder emails' do
      before do
        @mail = UserMailer.with(
          user: user,
          email_address: user.email_addresses.first,
        ).in_person_ready_to_verify_reminder(enrollment:)
        allow(view).to receive(:message).and_return(@mail)
        allow(view).to receive(:attachments).and_return(@mail.attachments)
        @sp_name = sp_name
        @logo_url = logo_url

        render
      end

      it_behaves_like 'a barcode email'
    end
  end
end
