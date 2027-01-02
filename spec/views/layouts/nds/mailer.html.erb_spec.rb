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
      expect(rendered).to have_css(
        ".email-header a[href='#{MarketingSite.base_url}'] img[src*='.mail']",
      )
    end

    it 'links the app logo to the homepage in the language of the email' do
      I18n.with_locale(:es) do
        render

        expect(MarketingSite.base_url).to end_with('/es/')
        expect(rendered).to have_css(".email-header a[href='#{MarketingSite.base_url}']")
      end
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
end
