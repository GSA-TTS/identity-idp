require 'rails_helper'

RSpec.describe 'password_capture/passkey.html.erb' do
  before do
    allow(FeatureManagement).to receive(:passkey_unlock_enabled?).and_return(true)
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:user_session).and_return({ webauthn_challenge: [1, 2, 3] })
    @passkey_credentials = [{ id: 'YWJj', transports: ['internal'] }]
    render
  end

  [false, true].each do |nds|
    context "with nds_layout? #{nds}" do
      let(:nds_layout) { nds }

      it 'asks for a passkey, says what it is for, and offers a way out' do
        expect(rendered).to have_css('h1', text: t('nds.webauthn_verification.platform_heading'))
        expect(rendered).to have_content(t('passkey_unlock.open.info'))
        expect(rendered).to have_css("form#webauthn-form[action='#{capture_password_path}']")
        expect(rendered).to have_css(
          "lg-webauthn-verify-button[data-prf-salt='#{UnlockKeys::Vault.prf_salt}']",
        )
        expect(rendered).to have_field('prf_output', type: 'hidden')
        expect(rendered).to have_link(t('links.cancel'), href: account_path)
        expect(rendered).to_not have_field(type: 'password')
      end
    end
  end
end
