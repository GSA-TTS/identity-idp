require 'rails_helper'

RSpec.describe 'idv/phone_required/show.html.erb' do
  before do
    allow(view).to receive(:nds_layout?).and_return(true)
  end

  it 'has a localized title' do
    expect(view).to receive(:title=).with(t('nds.phone_required.heading'))

    render
  end

  context 'when rendered' do
    before { render }

    it 'renders the warning card with the phone-required copy and an exit action' do
      expect(rendered).to have_css('.nds-status-icon--warning')
      expect(rendered).to have_css('h1', count: 1)
      expect(rendered).to have_css('.auth--form-page h1', text: t('nds.phone_required.heading'))
      expect(rendered).not_to have_css('.auth__form-page-body hr.divider')
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: t('nds.idv_status.phone_required'),
      )
      expect(rendered).to have_css(
        '.auth__actions a.usa-button',
        text: t('links.exit_login', app_name: APP_NAME),
      )
    end

    it 'sets the verification header progress to the hybrid handoff substep' do
      expect(Capybara.string(view.content_for(:nds_header_progress))).to have_css(
        '.usa-sr-only',
        text: t('step_indicator.substep', current: 3, total: 12),
      )
    end
  end
end
