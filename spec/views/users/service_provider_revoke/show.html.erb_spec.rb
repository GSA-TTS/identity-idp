require 'rails_helper'

RSpec.describe 'users/service_provider_revoke/show.html.erb' do
  let(:service_provider) { create(:service_provider, friendly_name: 'Social Security') }

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    assign(:service_provider, service_provider)
  end

  context 'in the legacy layout' do
    let(:nds_layout) { false }

    # The legacy view passes the id positionally, which a view spec can't route without a request.
    before { allow(view).to receive(:service_provider_revoke_url).and_return('/revoke') }

    it 'renders the legacy consent copy with a continue button and cancel link' do
      render

      expect(rendered).to have_css('h1', text: t('titles.revoke_consent'))
      expect(rendered).to have_button(t('forms.buttons.continue'))
      expect(rendered).to have_link(t('links.cancel'), href: account_connected_services_path)
      expect(rendered).not_to have_css('.auth--form-page')
    end
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'shows the account header' do
      render

      expect(view.content_for(:nds_account_header)).to eq('true')
    end

    it 'renders the disconnect question and what disconnecting means' do
      render

      expect(rendered).to have_css(
        '.auth--form-page h1',
        text: t('nds.dashboard_home.disconnect_heading', sp_name: 'Social Security'),
      )
      expect(rendered).to have_css(
        '.auth__intro-description',
        text: t(
          'nds.dashboard_home.disconnect_description',
          sp_name: 'Social Security',
          app_name: APP_NAME,
        ),
      )
    end

    it 'renders stretched large destructive disconnect and tertiary cancel buttons' do
      render

      actions = Capybara.string(rendered).find('.auth__actions .actions.actions--align-stretch')
      expect(actions).to have_css(
        "form[action='#{service_provider_revoke_url(sp_id: service_provider.id)}'] " \
          "input[name='_method'][value='delete']",
        visible: :all,
      )
      expect(actions).to have_button(
        t('account.revoke_consent.link_title'),
        class: %w[usa-button usa-button--danger usa-button--lg],
      )
      expect(actions).to have_link(
        t('links.cancel'),
        href: account_connected_services_path,
        class: %w[usa-button usa-button--tertiary usa-button--lg],
      )
    end
  end
end
