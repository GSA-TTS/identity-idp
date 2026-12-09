require 'rails_helper'

RSpec.describe 'users/sts_consent_revoke/show.html.erb' do
  let(:user) { create(:user, :fully_registered) }
  let(:consent) { create(:user_consent_sts, user:) }

  before do
    assign(:consent, consent)
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'shows the account header' do
      render

      expect(view.content_for(:nds_account_header)).to eq('true')
    end

    it 'asks to disconnect the America.gov service when its target is unknown' do
      render

      heading = t('nds.sts_consent_revoke.heading_generic', america_gov_name: AMERICA_GOV_NAME)
      expect(view.content_for(:title)).to eq(heading)
      expect(rendered).to have_css('h1', text: heading)
      expect(rendered).to have_content(
        t('account.connected_delegation.disconnect', america_gov_name: AMERICA_GOV_NAME),
      )
    end

    it 'names the target service when it has a service provider record' do
      create(:service_provider, issuer: consent.target_app, friendly_name: 'Test Target')

      render

      expect(rendered).to have_css(
        'h1',
        text: t('nds.dashboard_home.disconnect_heading', sp_name: 'Test Target'),
      )
    end

    it 'renders a destructive Disconnect button that submits a DELETE, and a Cancel link' do
      render

      expect(rendered).to have_css(
        "form[action='#{sts_consent_revoke_url(id: consent.id)}'] " \
        "input[name='_method'][value='delete']",
        visible: false,
      )
      expect(rendered).to have_css(
        'button.usa-button--danger',
        text: t('account.revoke_consent.link_title'),
      )
      expect(rendered).to have_link(t('links.cancel'), href: account_connected_services_path)
    end
  end

  context 'in the legacy layout' do
    let(:nds_layout) { false }

    it 'keeps the legacy Revoke Consent page' do
      render

      expect(view.content_for(:title)).to eq(t('titles.revoke_consent'))
      expect(rendered).to have_button(t('forms.buttons.continue'))
      expect(rendered).not_to have_css('.usa-button--danger')
    end
  end
end
