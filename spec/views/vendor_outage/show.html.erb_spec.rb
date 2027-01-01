require 'rails_helper'

RSpec.describe 'vendor_outage/show.html.erb' do
  let(:show_gpo_option) { false }
  let(:nds_layout) { false }

  subject(:rendered) { render }

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    @show_gpo_option = show_gpo_option
  end

  it 'does not render gpo option' do
    expect(rendered).not_to have_link(t('idv.troubleshooting.options.verify_by_mail'))
  end

  context 'gpo option shown' do
    let(:show_gpo_option) { true }

    it 'renders gpo option' do
      expect(rendered).to have_link(t('idv.troubleshooting.options.verify_by_mail'))
    end
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'renders the status page as a tertiary new-tab option' do
      expect(rendered).to have_css('.auth--form-page h1', text: t('nds.idv_status.outage_heading'))
      expect(rendered).to have_css(
        '.troubleshooting-options a.usa-button--tertiary[target=_blank]',
        text: t('nds.idv_status.status_page'),
      )
    end

    it 'omits the divider when there is no outage message' do
      expect(rendered).not_to have_css('hr.divider')
    end

    context 'with an outage message' do
      before { @specific_message = 'Outage details' }

      it 'renders the message as the intro without a divider' do
        expect(rendered).to have_css(
          '.auth__intro-description',
          text: t('nds.idv_status.outage_intro'),
        )
        expect(rendered).not_to have_css('hr.divider')
      end
    end

    it 'does not render a back link without a referer' do
      expect(rendered).not_to have_link(t('forms.buttons.back'))
    end

    context 'with a go-back path' do
      before { allow(view).to receive(:go_back_path).and_return('/verify') }

      it 'renders a tertiary back button' do
        expect(rendered).to have_link(t('forms.buttons.back'), href: '/verify')
      end
    end

    context 'gpo option shown' do
      let(:show_gpo_option) { true }

      it 'renders verify by mail as the primary action' do
        expect(rendered).to have_css(
          '.auth__actions > a.usa-button:not(.usa-button--tertiary)',
          text: t('nds.phone_errors.gpo_button'),
        )
      end
    end
  end
end
