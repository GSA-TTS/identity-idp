require 'rails_helper'

RSpec.describe 'accounts/personal_keys/new.html.erb' do
  before do
    allow(view).to receive(:current_user).and_return(create(:user, :fully_registered))
    allow(view).to receive(:nds_layout?).and_return(nds)
  end

  context 'in the legacy layout' do
    let(:nds) { false }

    it 'renders the legacy page' do
      render

      expect(rendered).to have_content(t('account.personal_key.get_new'))
      expect(rendered).to have_button(t('forms.buttons.continue'))
      expect(rendered).not_to have_css('.auth--form-page')
    end
  end

  context 'in the NDS layout' do
    let(:nds) { true }

    it 'renders the Product Flows form page' do
      render

      expect(view.content_for(:nds_account_header)).to eq('true')
      expect(view.content_for(:nds_page_density)).to eq('mobile-compact')
      expect(rendered).to have_css('.auth--form-page h1', text: t('account.personal_key.get_new'))
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: t('account.personal_key.get_new_description'),
      )
    end

    it 'continues with a primary button and offers a tertiary cancel' do
      render

      expect(rendered).to have_css(
        ".auth__actions form[action='#{create_new_personal_key_path}'] button.usa-button",
        text: t('forms.buttons.continue'),
      )
      expect(rendered).to have_css(
        ".auth__actions a.usa-button--tertiary[href='#{account_path}']",
        text: t('links.cancel'),
      )
    end
  end
end
