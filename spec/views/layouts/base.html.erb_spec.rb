require 'rails_helper'

RSpec.describe 'layouts/base.html.erb' do
  before do
    view.title = 'Example'
  end

  it 'includes expected OpenGraph metadata' do
    render

    expect(rendered).to have_css('meta[name="og:site_name"][content~=""]', visible: false)
  end

  describe 'refresh' do
    it 'renders no refresh by default' do
      render

      expect(rendered).not_to have_css('meta[http-equiv="refresh"]', visible: false)
      expect(rendered).not_to include('http-equiv="refresh"')
    end

    it 'renders a noscript-only refresh for wait pages' do
      view.content_for(:noscript_meta_refresh) { '15' }

      render

      expect(rendered).to include(
        '<noscript><meta content="15" http-equiv="refresh" /></noscript>',
      )
      expect(rendered.scan('http-equiv="refresh"').length).to eq(1)
    end
  end

  context 'with dark mode off' do
    before { allow(IdentityConfig.store).to receive(:dark_mode_enabled).and_return(false) }

    it 'stays in light mode' do
      render

      expect(rendered).not_to have_css('html.dark-mode', visible: false)
      expect(rendered).not_to have_css('meta[name="color-scheme"]', visible: false)
      expect(rendered).to have_css('meta[name="theme-color"][content="#ffffff"]', visible: false)
      expect(rendered).not_to have_css('link[href*="dark-mode"]', visible: false)
    end
  end

  context 'with dark mode on' do
    before { allow(IdentityConfig.store).to receive(:dark_mode_enabled).and_return(true) }

    it 'follows the device appearance' do
      render

      expect(rendered).to have_css('html.no-js.dark-mode', visible: false)
      expect(rendered).to have_css(
        'meta[name="color-scheme"][content="light dark"]',
        visible: false,
      )
      expect(rendered).to have_css(
        'meta[name="theme-color"][content="#121212"][media="(prefers-color-scheme: dark)"]',
        visible: false,
      )
      expect(rendered).to have_css(
        'link[href*="dark-mode"][media="(prefers-color-scheme: dark)"]',
        visible: false,
      )
    end
  end
end
