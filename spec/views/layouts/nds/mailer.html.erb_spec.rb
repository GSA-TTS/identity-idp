require 'rails_helper'

RSpec.describe 'layouts/nds/mailer.html.erb' do
  let(:user) { build_stubbed(:user) }

  context 'signup_with_your_email emails' do
    before do
      @mail = NDS::UserMailer.with(user: user, email_address: user.email_addresses.first)
        .signup_with_your_email(request_id: nil)
      allow(view).to receive(:message).and_return(@mail)
      allow(view).to receive(:attachments).and_return(@mail.attachments)

      render
    end

    it 'includes the message subject as the title' do
      expect(rendered).to have_title @mail.subject
    end

    it 'links the attached app logo to the Login.gov homepage' do
      expect(rendered).to have_css(".email-header a[href='https://login.gov/'] img[src*='.mail']")
    end

    it 'includes alt text for app logo that reads Login.gov' do
      expect(rendered).to have_css("img[alt='#{APP_NAME}']")
    end

    it 'previews the first paragraph in the inbox without repeating it in plain text' do
      html = Capybara.string(@mail.html_part.body.to_s)
      first_paragraph = html.first('.email-content p').text.squish
      expect(html).to have_css('.email-preheader', text: first_paragraph, visible: :all)
      plain_text = Premailer.new(@mail.html_part.body.to_s, with_html_string: true).to_plain_text
      expect(plain_text.squish.scan(first_paragraph).size).to eq(1)
    end

    it 'includes the message subject in the body' do
      expect(rendered).to have_content @mail.subject
    end

    it 'identifies GSA and links to the Help Center and privacy policy in the footer' do
      expect(rendered).to have_css(
        ".email-footer__logo a[href='https://www.gsa.gov/'] img[alt='#{t('nds.mailer.gsa_name')}']",
      )
      footer = Capybara.string(rendered).find('.email-footer__copy')
      expect(footer).to have_text(
        t('nds.mailer.official_communication', agency: t('nds.mailer.gsa_name')),
      )
      expect(footer).to have_link(t('nds.mailer.help_link'), href: MarketingSite.help_url)
      expect(footer).to have_link(
        t('nds.mailer.privacy_link'), href: MarketingSite.security_and_privacy_practices_url
      )
      expect(footer).to have_css('a', count: 2)
    end
  end

  context 'in-person proofing' do
    let(:user) { create(:user, :with_pending_in_person_enrollment) }
    let(:sp_name) { 'Friendly Service Provider' }
    let(:service_provider) do
      create(:service_provider, friendly_name: sp_name)
    end
    let(:enrollment) { create(:in_person_enrollment, :pending, service_provider: service_provider) }

    shared_examples 'a barcode email' do
      it 'names GSA, not the partner, in the agency statement' do
        expect(rendered).to have_css(
          '.email-footer__copy',
          text: t('nds.mailer.official_communication', agency: t('nds.mailer.gsa_name')),
        )
      end

      it 'leaves the partner agency out of the header' do
        expect(rendered).not_to have_css('.email-header', text: sp_name)
      end
    end

    context 'ready to verify emails' do
      before do
        @mail = NDS::UserMailer.with(
          user: user,
          email_address: user.email_addresses.first,
        ).in_person_ready_to_verify(enrollment:)
        allow(view).to receive(:message).and_return(@mail)
        allow(view).to receive(:attachments).and_return(@mail.attachments)

        render
      end

      it_behaves_like 'a barcode email'
    end

    context 'ready to verify reminder emails' do
      before do
        @mail = NDS::UserMailer.with(
          user: user,
          email_address: user.email_addresses.first,
        ).in_person_ready_to_verify_reminder(enrollment:)
        allow(view).to receive(:message).and_return(@mail)
        allow(view).to receive(:attachments).and_return(@mail.attachments)

        render
      end

      it_behaves_like 'a barcode email'
    end
  end
end
