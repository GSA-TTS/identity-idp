require 'rails_helper'

RSpec.describe 'account_recovery/confirm_request/show.html.erb' do
  before do
    allow(view).to receive(:email).and_return('signed-in@example.com')
  end

  it 'has a localized title' do
    expect(view).to receive(:title=).with(t('account_recovery.confirm_request.header'))

    render
  end

  %i[en es fr zh].each do |locale|
    it "renders the confirmation with a help link in #{locale}" do
      I18n.with_locale(locale) do
        render

        expect(rendered).to have_css('h1', text: 'Check your email')
        expect(rendered).to have_css('strong', text: 'signed-in@example.com')
        expect(rendered).to have_css(
          'p',
          text: 'We sent an email to signed-in@example.com ' \
                'with instructions to recover your account.',
          count: 1,
        )
        expect(rendered).to have_css('p', count: 1)
        expect(rendered).to have_css(
          'h2',
          text: t('components.troubleshooting_options.default_heading'),
        )
        help_url = MarketingSite.help_center_article_url(
          category: 'trouble-signing-in',
          article: 'issues-with-authentication-methods',
        )
        expect(rendered).to have_css(
          "a[href='#{help_url}'][target='_blank']",
          text: 'How account recovery works',
        )
      end
    end
  end

  it 'escapes the email address' do
    allow(view).to receive(:email).and_return('<script>alert(1)</script>@example.com')

    render

    expect(rendered).not_to have_css('script')
    expect(rendered).to include('&lt;script&gt;')
  end

  it 'offers a resend action ahead of the help link' do
    assign(:resend_token, 'signed-resend-token')

    render

    expect(rendered).to have_css('.troubleshooting-options__options > li', count: 2)
    expect(rendered).to have_css(
      '.troubleshooting-options__options > li:first-child a[href="#"]',
      text: t('account_recovery.confirm_request.resend_email'),
    )
    expect(rendered).to have_css(
      'form[action="/account_recovery/resend_request"][method="post"]',
    )
    expect(rendered).to include('signed-resend-token')
    expect(rendered).not_to have_link(href: account_path)
  end

  it 'offers only the help link without a signed token' do
    render

    expect(rendered).not_to have_link(t('account_recovery.confirm_request.resend_email'))
    expect(rendered).not_to have_css('form, button')
    expect(rendered).to have_css('a', count: 1)
  end
end
