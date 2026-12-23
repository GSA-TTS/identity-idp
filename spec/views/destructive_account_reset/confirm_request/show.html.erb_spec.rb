require 'rails_helper'

RSpec.describe 'destructive_account_reset/confirm_request/show.html.erb' do
  let(:email) { 'foo@bar.com' }
  let(:sms_phone) { true }
  let(:waiting_period) { '24 hours' }

  before do
    allow(view).to receive(:email).and_return(email)
    allow(view).to receive(:sms_phone).and_return(sms_phone)
    allow(view).to receive(:waiting_period).and_return(waiting_period)
    allow(view).to receive(:nds_layout?).and_return(false)
  end

  it 'has a localized title' do
    expect(view).to receive(:title=).with(t('titles.verify_email'))

    render
  end

  it 'does not render the NDS form-page card' do
    render
    expect(rendered).not_to have_selector('.auth--form-page')
  end

  context 'in the NDS layout' do
    before do
      allow(view).to receive(:nds_layout?).and_return(true)
    end

    it 'renders the check your email heading with the email address' do
      render

      expect(rendered).to have_selector('section.auth.auth--form-page')
      expect(rendered).to have_css('h1', count: 1)
      expect(rendered).to have_css(
        '.auth__intro h1',
        text: t('headings.verify_email'),
      )
      expect(rendered).to have_css('.auth__intro-description strong', text: email)
    end

    it 'says in the intro that the account is not deleted yet' do
      render

      expect(rendered).to have_css(
        '.auth__intro-description',
        text: 'Your account isn’t deleted yet.',
      )
    end

    it 'renders the heads up info alert with the waiting period and cancel notes' do
      render

      expect(rendered).not_to have_css('.card')
      alert = Capybara.string(rendered).find('.usa-alert--info')
      expect(alert).to have_css(
        '.usa-alert__heading',
        text: t('nds.destructive_account_reset.confirm_request.heads_up'),
      )
      expect(alert).to have_css(
        '.usa-alert__text',
        text: t('nds.destructive_account_reset.confirm_request.second_email', waiting_period:),
      )
      expect(alert).to have_css(
        '.usa-alert__text',
        text: t('nds.destructive_account_reset.confirm_request.cancel_note'),
      )
      expect(rendered).to have_content(waiting_period)
    end

    it 'does not link the cancel note, since cancelling requires the emailed token' do
      render

      expect(rendered).not_to have_css('.usa-alert a')
    end

    it 'omits the SMS security note, which Product Flows does not show' do
      render

      expect(rendered).not_to have_content(
        t('destructive_account_reset.confirm_request.security_note'),
      )
    end
  end
end
