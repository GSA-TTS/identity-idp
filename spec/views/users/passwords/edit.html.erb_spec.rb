require 'rails_helper'

RSpec.describe 'users/passwords/edit.html.erb' do
  let(:required_password_change) { false }
  let(:user) { build_stubbed(:user) }

  before do
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:nds_layout?).and_return(false)
    @update_user_password_form = UpdateUserPasswordForm.new(user: user)
    @update_password_presenter = UpdatePasswordPresenter.new(
      user: user,
      required_password_change: required_password_change,
    )
  end

  it 'has a localized title' do
    expect(view).to receive(:title=).with(t('titles.edit_info.password'))

    render
  end

  it 'has a localized heading' do
    render

    expect(rendered).to have_content t('headings.edit_info.password')
  end

  it 'sets form autocomplete to off' do
    render

    expect(rendered).to have_xpath("//form[@autocomplete='off']")
  end

  it 'contains minimum password length requirements and warnings' do
    render

    expect(rendered).to have_content strip_tags(
      t(
        'instructions.password.info.lead_html',
        min_length: Devise.password_length.min,
      ),
    )
    expect(rendered).to have_content strip_tags(t('users.edit_info.link'))
    expect(rendered).to have_content strip_tags(t('users.edit_info.warning'))
  end

  it 'has aria described by' do
    render

    expect(rendered).to have_selector('[aria-describedby="password-description"]')
  end

  [false, true].each do |nds|
    context "with an account that has no password and nds_layout? #{nds}" do
      let(:user) { build_stubbed(:user, password: nil) }

      it 'asks for a first password, and says what it is for' do
        allow(view).to receive(:nds_layout?).and_return(nds)
        render

        heading = nds ? t('nds.passwords.new.heading') : t('forms.confirmation.show_hdr')
        expect(rendered).to have_css('h1', text: heading)
        expect(rendered).to have_content(
          t('idv.messages.enter_password.message', app_name: APP_NAME),
        )
        expect(rendered).to have_button(t('forms.buttons.continue'))
        expect(rendered).to_not have_content(t('users.edit_info.warning'))
      end
    end
  end

  context 'required password change' do
    let(:required_password_change) { true }

    it 'has alert component content for required password change' do
      render

      expect(rendered).to have_content t('users.password_compromised.warning', app_name: APP_NAME)
    end

    it 'has a submit content for submission page' do
      render

      expect(rendered).to have_content I18n.t('forms.passwords.edit.buttons.submit')
    end

    it 'does not have cancel content for submission page' do
      render
      expect(rendered).to_not have_content(t('links.cancel'))
    end

    describe 'compromised-password alert bucket-conditional rendering' do
      context 'legacy bucket' do
        it 'renders a plain non-dismissible usa-alert, no mount/close' do
          render
          expect(rendered).to have_css(
            '.usa-alert.usa-alert--warning > .usa-alert__body > .usa-alert__text',
          )
          expect(rendered).not_to have_css('lg-alert')
          expect(rendered).not_to have_css('.usa-alert__close')
        end
      end

      context 'nds bucket' do
        before { allow(view).to receive(:nds_layout?).and_return(true) }

        it 'stays non-dismissible: no mount/close button' do
          render
          expect(rendered).to have_css(
            '.usa-alert.usa-alert--warning > .usa-alert__body > .usa-alert__text',
          )
          expect(rendered).not_to have_css('lg-alert')
          expect(rendered).not_to have_css('.usa-alert__close')
        end
      end
    end
  end

  context 'in the NDS layout' do
    before { allow(view).to receive(:nds_layout?).and_return(true) }

    it 'renders the Product Flows form page with the account header' do
      render

      expect(view.content_for(:nds_account_header)).to eq('true')
      expect(view.content_for(:nds_page_density)).to eq('mobile-compact')
      expect(rendered).to have_css(
        'section.auth.auth--form-page h1',
        text: t('nds.reset_password.heading'),
      )
      expect(rendered).to have_css(
        '.auth__intro-description p#password-description',
        text: "#{t('nds.passwords.new.info')} #{t('users.edit_info.warning')}",
      )
    end

    it 'renders the new password, confirmation and strength fields' do
      render

      expect(rendered).to have_field(t('forms.password'), type: 'password')
      expect(rendered).to have_field(
        t('components.password_confirmation.confirm_label'),
        type: 'password',
      )
      expect(rendered).to have_css('.password-strength', visible: :all)
      expect(rendered).not_to have_content(t('forms.passwords.edit.labels.password'))
    end

    it 'continues with a primary button and offers a tertiary cancel' do
      render

      expect(rendered).to have_css(
        "form[action='#{manage_password_path}'] button.usa-button[type=submit]",
        text: t('forms.buttons.continue'),
      )
      expect(rendered).to have_css(
        "a.usa-button--tertiary[href='#{account_path}']",
        text: t('links.cancel'),
      )
    end

    context 'when the password change is required' do
      let(:required_password_change) { true }

      it 'shows the compromised password warning and no cancel' do
        render

        expect(rendered).to have_css(
          '.usa-alert--warning',
          text: t('users.password_compromised.warning', app_name: APP_NAME),
        )
        expect(rendered).not_to have_link(t('links.cancel'))
      end
    end
  end
end
