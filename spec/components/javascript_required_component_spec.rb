require 'rails_helper'

RSpec.describe JavascriptRequiredComponent, type: :component do
  include Rails.application.routes.url_helpers

  let(:header) { 'You must enable JavaScript' }
  let(:intro) { nil }
  let(:location) { 'example' }
  let(:content) { 'JavaScript-required content' }

  subject(:rendered) do
    render_inline described_class.new(header:, intro:, location:).with_content(content)
  end

  it 'renders instructions to enable JavaScript' do
    first_resource = described_class::BROWSER_RESOURCES.first

    expect(rendered).to have_css('noscript h1', text: header)
    expect(rendered).to have_css('noscript p', count: 2)
    expect(rendered).to have_link(first_resource[:name], href: first_resource[:url])
  end

  context 'in the NDS bucket' do
    before do
      allow_any_instance_of(described_class).to receive(:nds_bucket?).and_return(true)
    end

    it 'renders the instructions as a design system status page' do
      expect(rendered).to have_css(
        'noscript section.status-page h1.status-page__heading', text: header
      )
      expect(rendered).to have_css(
        'noscript .status-page__media.nds-status-icon--error svg.usa-icon',
      )
      expect(rendered).to have_css(
        'noscript .status-page__body.copy.copy--muted ul.usa-list li', count: 4
      )
      expect(rendered).not_to have_css('noscript .page-heading, noscript .alert-icon')
    end
  end

  describe 'browser resource links' do
    def links
      Nokogiri::HTML.fragment(rendered.at_css('noscript').inner_html).css('a[target=_blank]')
    end

    it 'marks them with the legacy external link class' do
      expect(links.size).to eq(described_class::BROWSER_RESOURCES.size)
      expect(links).to all(satisfy { |link| link['class'].to_s.include?('usa-link--external') })
    end

    context 'when the view context resolves to the NDS layout' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:nds_layout?).and_return(true)
      end

      it 'omits the legacy external link class' do
        expect(rendered).to have_css('noscript section.status-page')
        expect(links.size).to eq(described_class::BROWSER_RESOURCES.size)
        expect(links).to all(satisfy { |link| !link['class'].to_s.include?('usa-link--external') })
      end
    end
  end

  it 'renders content for JavaScript-enabled environments' do
    expect(rendered).to have_css('.js', text: content)
    expect(rendered).not_to have_content(t('components.javascript_required.enabled_alert'))
  end

  it 'loads css resource for setting session key in JavaScript-disabled environments' do
    expect(rendered).to have_css("noscript link[href='#{no_js_detect_css_path(location:)}']")
  end

  context 'with intro' do
    let(:intro) { 'To complete this process, you must enable JavaScript' }

    it 'renders instructions to enable JavaScript' do
      expect(rendered).to have_css('noscript p', text: intro)
      expect(rendered).to have_css('noscript p', count: 3)
    end
  end

  context 'with session which was previously no-js' do
    before do
      vc_test_controller.session[NoJsController::SESSION_KEY] = true
    end

    it 'renders alert confirming successful enabling of JS' do
      expect(rendered).to have_content(t('components.javascript_required.enabled_alert'))
    end

    it 'only renders the alert once' do
      rendered

      second_rendered = render_inline described_class.new(header:, location:)

      expect(second_rendered).not_to have_content(t('components.javascript_required.enabled_alert'))
    end
  end
end
