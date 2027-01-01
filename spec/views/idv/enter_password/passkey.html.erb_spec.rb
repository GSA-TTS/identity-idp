require 'rails_helper'

RSpec.describe 'idv/enter_password/passkey.html.erb' do
  before do
    allow(FeatureManagement).to receive(:passkey_unlock_enabled?).and_return(true)
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:current_user).and_return(build_stubbed(:user, :fully_registered))
    allow(view).to receive(:user_session).and_return({ webauthn_challenge: [1, 2, 3] })
    allow(view).to receive(:step_indicator_steps)
      .and_return(Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS)
    allow(view).to receive(:step_indicator_step).and_return(:re_enter_password)
    @passkey_credentials = [{ id: 'YWJj', transports: ['internal'] }]
    render
  end

  [false, true].each do |nds|
    context "with nds_layout? #{nds}" do
      let(:nds_layout) { nds }

      it 'asks for a passkey, says what it is for, and offers to create a password instead' do
        expect(rendered).to have_css('h1', text: t('nds.webauthn_verification.platform_heading'))
        expect(rendered).to have_content(t('passkey_unlock.protect.info', app_name: APP_NAME))
        expect(rendered).to have_css("form#webauthn-form[action='#{idv_enter_password_path}']")
        expect(rendered).to have_field('_method', with: 'put', type: 'hidden')
        expect(rendered).to have_css(
          "lg-webauthn-verify-button[data-prf-salt='#{UnlockKeys::Vault.prf_salt}']",
        )
        expect(rendered).to have_field('prf_output', type: 'hidden')
        expect(rendered).to have_link(
          t('passkey_unlock.create_password'), href: manage_password_path
        )
        expect(rendered).to_not have_field(type: 'password')
      end

      it 'shows how far along the person is' do
        progress = view.content_for(nds ? :nds_header_progress : :pre_flash_content)

        expect(progress).to have_css(
          nds ? '.progress__step[aria-current="step"]' : '.step-indicator__step--current',
        )
      end
    end
  end
end
