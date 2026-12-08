require 'rails_helper'

RSpec.describe 'sign_in_security_check_failed/show.html.erb' do
  subject(:rendered) { render }

  before do
    allow(view).to receive(:nds_layout?).and_return(false)
  end

  it 'sets a title' do
    expect(view).to receive(:title=).with(t('security_check_failed.title'))
    render
  end

  it 'renders the heading' do
    expect(rendered).to have_selector('h1', text: t('security_check_failed.title'))
  end

  it 'does not render the NDS form-page card in the default layout' do
    expect(rendered).to_not have_selector('.auth--form-page')
  end

  context 'in the NDS layout' do
    before do
      allow(view).to receive(:nds_layout?).and_return(true)
    end

    it 'renders the form page with the heading' do
      expect(rendered).to have_selector('section.auth.auth--form-page')
      expect(rendered).to have_selector(
        '.auth--form-page h1',
        text: t('security_check_failed.title'),
      )
    end

    it 'renders the warning status-icon badge above the heading' do
      expect(rendered).to have_selector('.auth__header--with-media .nds-status-icon--warning')
      expect(rendered).to have_selector('.nds-status-icon--warning .usa-icon')
    end

    it 'renders no divider under the heading' do
      expect(rendered).not_to have_selector('hr.divider')
    end

    it 'renders the details, learn-more link, and info list' do
      expect(rendered).to have_selector(
        '.auth__intro-description',
        text: t('security_check_failed.details'),
      )
      expect(rendered).to have_selector(
        '.auth__intro-description a[target=_blank]',
        text: t('nds.security_check_failed.learn_more'),
      )
      expect(rendered).to have_selector('.auth__form-page-body .copy--muted ul.list li', count: 3)
    end

    it 'omits the contact and back actions, as in Product Flows' do
      expect(rendered).to_not have_selector('.auth__actions')
      expect(rendered).to_not have_content(t('security_check_failed.contact', app_name: APP_NAME))
      expect(rendered).to_not have_link(t('forms.buttons.back'))
    end

    it 'does not render any l13n markers' do
      expect(rendered).not_to include('%{')
    end
  end
end
