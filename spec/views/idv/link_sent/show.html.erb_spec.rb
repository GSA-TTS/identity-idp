require 'rails_helper'

RSpec.describe 'idv/link_sent/show.html.erb' do
  let(:nds_layout) { false }
  let(:polling) { true }

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(FeatureManagement).to receive(:doc_capture_polling_enabled?).and_return(polling)
    render template: 'idv/link_sent/show', locals: { phone: '(202) 555-1212' }
  end

  it 'renders the legacy heading and continue form' do
    expect(rendered).to have_css('h1', text: t('doc_auth.headings.text_message'))
    expect(rendered).to have_button(t('forms.buttons.continue'))
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'renders a centered form page with the icon, instructions and progress' do
      expect(view.content_for?(:nds_header_progress)).to eq(true)
      expect(rendered).not_to have_css('dialog')
      expect(rendered).to have_css(
        '.auth--form-page .auth__header--with-media img[src*="devices"][width="87"][height="65"]',
      )
      expect(rendered).to have_css('.auth__intro h1', text: t('nds.link_sent.heading'))
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: t('nds.link_sent.instructions'),
      )
      expect(rendered).to have_css('.copy--muted', text: t('nds.link_sent.keep_open'))
      expect(rendered).not_to have_text(t('doc_auth.info.you_entered'))
    end

    it 'keeps the continue form and the polling hook' do
      expect(rendered).to have_css(
        ".auth__actions form.link-sent-continue-button-form[action='#{idv_link_sent_url}']",
      )
      expect(rendered).to have_button(t('forms.buttons.continue'))
      expect(rendered).to have_css('.auth__actions script', text: 'display-none', visible: :all)
      expect(rendered).to have_css(
        "script[data-status-endpoint='#{idv_link_sent_poll_url}']",
        visible: :all,
      )
    end

    context 'without polling' do
      let(:polling) { false }

      it 'omits the polling hook and keeps Continue visible' do
        expect(rendered).not_to have_css('script[data-status-endpoint]', visible: :all)
        expect(rendered).not_to have_css('script', text: 'display-none', visible: :all)
      end
    end
  end
end
