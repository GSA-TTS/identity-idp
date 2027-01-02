require 'rails_helper'

RSpec.describe 'users/phone_setup/index.html.erb' do
  let(:user) { build_stubbed(:user) }

  before do
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:nds_layout?).and_return(false)

    @new_phone_form = NewPhoneForm.new(user:)

    @presenter = SetupPresenter.new(
      current_user: user,
      user_fully_authenticated: false,
      user_opted_remember_device_cookie: true,
      remember_device_default: true,
    )
  end

  it 'sets form autocomplete to off' do
    expect(render).to have_xpath("//form[@autocomplete='off']")
  end

  it 'renders a link to choose a different option' do
    expect(render).to have_link(
      t('two_factor_authentication.choose_another_option'),
      href: authentication_methods_setup_path,
    )
  end

  context 'voip numbers' do
    it 'tells users to not use VOIP numbers' do
      expect(render).to have_content(
        t('two_factor_authentication.two_factor_choice_options.phone_info_no_voip'),
      )
    end
  end

  context 'recaptcha enabled' do
    before do
      allow(FeatureManagement).to receive(:phone_recaptcha_enabled?).and_return(true)
    end

    it 'contains link to Google policy page' do
      render

      expect(rendered).to have_content(t('notices.sign_in.recaptcha.disclosure_statement'))
    end

    it 'links to the mobile terms of service' do
      render

      expect(rendered).to have_link(
        t('two_factor_authentication.mobile_terms_of_service'),
        href: MarketingSite.messaging_practices_url,
      )
    end
  end

  context 'recaptcha disabled' do
    before do
      allow(FeatureManagement).to receive(:phone_recaptcha_enabled?).and_return(false)
    end

    it 'links to the mobile terms of service' do
      render

      expect(rendered).to have_link(
        t('two_factor_authentication.mobile_terms_of_service'),
        href: MarketingSite.messaging_practices_url,
      )
    end
  end

  context 'phone vendor outage' do
    before do
      allow_any_instance_of(OutageStatus).to receive(:vendor_outage?).and_return(false)
      allow_any_instance_of(OutageStatus).to receive(:vendor_outage?).with(:sms).and_return(true)
    end

    it 'renders alert banner' do
      expect(render).to have_selector('.usa-alert.usa-alert--error')
    end
  end

  context 'nds bucket with an error from the server' do
    before do
      allow(view).to receive(:nds_layout?).and_return(true)
      allow(view).to receive(:in_multi_mfa_selection_flow?).and_return(false)
      allow(view).to receive(:enabled_mfa_methods_count).and_return(0)
      allow(view).to receive(:in_account_creation_flow?).and_return(true)
      @new_phone_form.errors.add(:phone, t('errors.messages.phone_duplicate'))
      render
    end

    it 'shows the error under the phone number and marks the field invalid' do
      region = Nokogiri::HTML(rendered).at_css('[data-nds-phone-error]')

      expect(region['hidden']).to be_nil
      expect(region.at_css('.usa-error-message').text)
        .to include(t('errors.messages.phone_duplicate'))
      expect(rendered).to have_css(
        "input#new_phone_form_phone[aria-invalid='true'][aria-describedby='#{region['id']}']",
      )
    end
  end

  context 'nds bucket' do
    before do
      allow(view).to receive(:nds_layout?).and_return(true)
      allow(view).to receive(:in_multi_mfa_selection_flow?).and_return(false)
      allow(view).to receive(:enabled_mfa_methods_count).and_return(enabled_mfa_methods_count)
      allow(view).to receive(:in_account_creation_flow?).and_return(in_account_creation_flow)
      render
    end

    let(:enabled_mfa_methods_count) { 0 }
    let(:in_account_creation_flow) { true }

    it 'renders the FormPageComponent card with the NDS heading' do
      expect(rendered).to have_css('.auth--form-page')
      expect(rendered).to have_css('.auth--form-page h1', text: t('nds.phone_setup.heading'))
    end

    it 'renders an empty hidden phone error region with no icon' do
      region = Nokogiri::HTML(rendered).at_css('[data-nds-phone-error]')
      error = region.at_css('.usa-error-message')

      expect(region['hidden']).not_to be_nil
      expect(error[:class].split).not_to include('text-left')
      expect(error.children).to be_empty
    end

    it 'renders the phone input and delivery preference radios' do
      expect(rendered).to have_css('.usa-phone-input')
      expect(rendered).to have_css(
        'details.usa-phone-input__country .usa-phone-input__country-toggle',
      )
      expect(rendered).to have_css(
        ".usa-phone-input__country-radio[name='new_phone_form[international_code]'][value='US']",
        visible: :all,
      )
      expect(rendered).to have_css(
        ".usa-phone-input input.usa-phone-input__input[type='tel'][name='new_phone_form[phone]']",
      )
      expect(rendered).to have_css('.radio-group')
      expect(rendered).to have_css(
        ".radio-group .radio__input[name='new_phone_form[otp_delivery_preference]'][value='sms']",
        visible: :all,
      )
      expect(rendered).to have_css(
        ".radio-group .radio__input[name='new_phone_form[otp_delivery_preference]'][value='voice']",
        visible: :all,
      )
    end

    it 'marks the required phone number valid until it is validated' do
      expect(rendered).to have_css('input.usa-phone-input__input[required][aria-invalid="false"]')
    end

    it 'visually hides the delivery preference legend for screen readers' do
      expect(rendered).to have_css(
        'legend.usa-sr-only',
        text: t('two_factor_authentication.otp_delivery_preference.title'),
      )
    end

    it 'posts the form to phone_setup_path with the send code button' do
      expect(rendered).to have_css("form[action='#{phone_setup_path}']")
      expect(rendered).to have_button(t('forms.buttons.send_one_time_code'))
    end

    it 'requires the phone number with the send code button enabled' do
      expect(rendered).to have_css("form[action='#{phone_setup_path}'] input[type=tel][required]")
      expect(rendered).not_to have_css('button[type=submit][disabled], [aria-disabled]')
    end

    it 'renders the phone label above the phone field' do
      expect(rendered).to have_css(
        '.usa-phone-input-group > label.usa-input__label--visible:first-child' \
        '[for="new_phone_form_phone"]',
        text: t('two_factor_authentication.phone_label'),
      )
      expect(rendered).to have_css(
        '.usa-phone-input-group > label.usa-input__label--visible + .usa-phone-input',
      )
      expect(rendered).not_to have_css('.usa-phone-input__label')
    end

    it 'hides the default delivery hint Figma omits, keeping it for unsupported methods' do
      hint = Capybara.string(rendered).find(
        '#otp_delivery_preference_instruction.usa-hint[data-hide-default-instruction]',
        visible: :all,
      )
      expect(hint[:hidden]).not_to be_nil
      expect(hint.text(:all).strip).to be_empty
    end

    it 'does not render the phishing warning alert Figma omits' do
      expect(@webauthn_platform_configured).to be_nil
      expect(rendered).not_to have_link(t('links.scams'))
      expect(rendered).not_to have_link(t('links.setup_ft_unlock'))
    end

    it 'links Mobile terms of service from the description' do
      expect(rendered).to have_css(
        '.auth__intro-description a.link',
        text: t('two_factor_authentication.mobile_terms_of_service'),
      )
      expect(rendered).to have_link(
        t('two_factor_authentication.mobile_terms_of_service'),
        href: MarketingSite.messaging_practices_url,
        count: 1,
      )
    end

    it 'renders a link to choose another method' do
      expect(rendered).to have_link(
        t('nds.mfa.choose_another_method'),
        href: authentication_methods_setup_path,
      )
    end

    context 'during account creation' do
      let(:in_account_creation_flow) { true }

      it 'sets the header progress to Security substep 1 / 2' do
        rendered
        progress = view.content_for(:nds_header_progress)
        expect(progress).to have_css('div.progress')
        expect(progress).to have_css(
          '.progress__step[aria-current="step"] .usa-sr-only',
          text: t('step_indicator.substep', current: 1, total: 2),
        )
      end

      context 'with a method already configured' do
        let(:enabled_mfa_methods_count) { 1 }

        it 'sets the header progress to Security substep 2 / 2' do
          rendered
          progress = view.content_for(:nds_header_progress)
          expect(progress).to have_css(
            '.progress__step[aria-current="step"] .usa-sr-only',
            text: t('step_indicator.substep', current: 2, total: 2),
          )
        end
      end
    end

    context 'during sign-in (not account creation)' do
      let(:in_account_creation_flow) { false }

      it 'does not render the header progress stepper' do
        rendered
        expect(view.content_for(:nds_header_progress)).to be_blank
      end
    end

    context 'adding a phone from the Account tab' do
      let(:in_account_creation_flow) { false }
      let(:user) { create(:user, :fully_registered) }

      it 'renders Product Flows account Add phone copy, legend, tile and Continue' do
        expect(view.content_for(:nds_account_header)).to eq('true')
        expect(rendered).to have_css('.auth--form-page h1', text: t('headings.add_info.phone'))
        expect(rendered).to have_css(
          'fieldset legend.usa-legend.usa-legend--centered',
          text: t('nds.phone_setup.delivery_question'),
        )
        expect(rendered).not_to have_content(
          t('two_factor_authentication.otp_delivery_preference.instruction'),
        )
        expect(rendered).to have_css(
          '.checkbox-group input.checkbox__input--tile' \
          '[name="new_phone_form[otp_make_default_number]"]',
          visible: :all,
        )
        expect(rendered).not_to have_content(
          t('two_factor_authentication.otp_make_default_number.title'),
        )
        expect(rendered).to have_button(t('forms.buttons.continue'))
      end
    end
  end
end
