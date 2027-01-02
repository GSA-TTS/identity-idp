require 'rails_helper'

RSpec.describe 'device_profiling_failed/show.html.erb' do
  subject(:rendered) { render }

  before do
    allow(view).to receive(:nds_layout?).and_return(false)
  end

  it 'sets a title' do
    expect(view).to receive(:title=).with(t('profiling_failed.title'))
    render
  end

  it 'renders the heading and exit link' do
    expect(rendered).to have_selector('h1', text: t('profiling_failed.title'))
    expect(rendered).to have_link(t('links.exit_login', app_name: APP_NAME), href: root_url)
  end

  it 'shows the configured contact number' do
    allow(IdentityConfig.store).to receive(:idv_contact_phone_number).and_return('(202) 555-0100')

    expect(rendered).to have_css('strong', text: '(202) 555-0100')
    expect(rendered).to have_css('strong', text: 'LG22')
  end

  it 'does not render the NDS form-page card in the default layout' do
    expect(rendered).to_not have_selector('.auth--form-page')
  end

  context 'in the NDS layout' do
    before do
      allow(view).to receive(:nds_layout?).and_return(true)
    end

    it 'renders the form-page card with the heading' do
      expect(rendered).to have_selector('section.auth.auth--form-page')
      expect(rendered).to have_selector('.auth--form-page h1', text: t('profiling_failed.title'))
    end

    it 'renders the error status-icon badge above the heading' do
      expect(rendered).to have_selector('.auth__header--with-media .nds-status-icon--error')
      expect(rendered).to have_selector('.nds-status-icon--error .usa-icon')
    end

    it 'renders no divider under the heading' do
      expect(rendered).not_to have_selector('hr.divider')
    end

    it 'renders the details body copy' do
      expect(rendered).to have_selector('.auth__intro-description p')
    end

    it 'links the configured contact number as a non-wrapping tel: link' do
      allow(IdentityConfig.store).to receive(:idv_contact_phone_number)
        .and_return('(202) 555-0100')

      expect(rendered).to have_css(
        ".auth__intro-description a.text-no-wrap[href='tel:2025550100']",
        text: '(202) 555-0100',
      )
    end

    it 'does not render an exit action' do
      expect(rendered).not_to have_selector('.auth__actions')
      expect(rendered).not_to have_link(t('links.exit_login', app_name: APP_NAME))
    end

    it 'does not render any l13n markers' do
      expect(rendered).not_to include('%{')
    end
  end
end
