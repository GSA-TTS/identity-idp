require 'rails_helper'

RSpec.describe 'idv/phone/new.html.erb', type: :view do
  let(:gpo_letter_available) { false }
  let(:skip_phone_verification) { false }
  let(:step_indicator_steps) { Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS }
  let(:nds_layout) { false }

  let(:presenter) do
    Idv::PhonePresenter.new(
      gpo_letter_available:,
      skip_phone_verification:,
      url_options: {},
    )
  end

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:user_signing_up?).and_return(false)
    allow(view).to receive(:user_fully_authenticated?).and_return(true)
    allow(view).to receive(:presenter).and_return(presenter)
    allow(view).to receive(:step_indicator_steps).and_return(step_indicator_steps)
    @idv_form = Idv::PhoneForm.new(user: build_stubbed(:user), previous_params: nil)
  end

  subject(:rendered) { render template: 'idv/phone/new' }

  context 'gpo letter available' do
    let(:gpo_letter_available) { true }

    it 'renders troubleshooting options' do
      expect(rendered).to have_link(t('idv.troubleshooting.options.learn_more_verify_by_phone'))
      expect(rendered).to have_link(t('idv.troubleshooting.options.verify_by_mail'))
    end
  end

  context 'gpo letter not available' do
    let(:gpo_letter_available) { false }

    it 'renders troubleshooting options' do
      expect(rendered).to have_link(t('idv.troubleshooting.options.learn_more_verify_by_phone'))
      expect(rendered).not_to have_link(t('idv.troubleshooting.options.verify_by_mail'))
    end
  end

  context 'user is can skip phone verification' do
    let(:skip_phone_verification) { true }

    it 'sets the page title for phone skip verification' do
      expect(view).to receive(:title=).with(t('titles.idv.phone_skip_verification'))
      rendered
    end

    it 'renders the skip phone verification title and description' do
      expect(rendered).to have_text(t('titles.idv.phone_skip_verification'))
      expect(rendered).to have_text(t('idv.messages.phone.description_skip_verification'))
    end
  end

  context 'user is not skipping phone verification' do
    let(:skip_phone_verification) { false }

    it 'sets the page title for phone verification' do
      expect(view).to receive(:title=).with(t('titles.idv.phone'))
      rendered
    end

    it 'renders the superior evidence title and description' do
      expect(rendered).to have_text(t('titles.idv.phone'))
      expect(rendered).to have_text(t('idv.messages.phone.description'))
    end
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'renders the phone card with the pill, delivery radios and send-code submit' do
      expect(rendered).to have_css('.auth--form-page h1', text: t('titles.idv.phone'))
      expect(rendered).to have_css('.auth__intro-description', text: t('nds.idv_phone.info'))
      expect(rendered).to have_css('.usa-phone-input input[name="idv_phone_form[phone]"]')
      expect(rendered).to have_css(
        'input.radio__input[name="idv_phone_form[otp_delivery_preference]"]',
        count: 2, visible: :all,
      )
      expect(rendered).to have_css(
        '.auth__actions button[type=submit]',
        text: t('forms.buttons.send_one_time_code'),
      )
      expect(rendered).to have_css('form[data-form-steps-wait]')
    end

    context 'after verifying information' do
      before { flash[:success] = t('doc_auth.forms.doc_success') }

      it 'shows the success as a toast instead of an alert' do
        expect(rendered).to have_css(
          'lg-toast.toast', text: t('nds.idv_phone.info_verified'), visible: :all
        )
        expect(rendered).not_to have_css('.usa-alert--success', visible: :all)
        expect(flash[:success]).to eq(t('doc_auth.forms.doc_success'))
      end
    end

    context 'with an error flash' do
      before { flash.now[:error] = t('idv.failure.timeout') }

      it 'keeps it as an alert' do
        expect(rendered).to have_css('.usa-alert--error', text: t('idv.failure.timeout'))
      end
    end

    it 'does not offer verify by mail without a letter' do
      expect(rendered).not_to have_link(t('nds.idv_phone.verify_by_mail'))
      expect(rendered).not_to have_css('.separator')
    end

    it 'renders the failed-number alert hidden, wired for the toggle script' do
      expect(rendered).to have_css(
        '#phone-already-submitted-alert[hidden][data-failed-phone-numbers="[]"] .usa-alert',
        text: t('idv.messages.phone.failed_number.alert_text'),
        visible: :all,
      )
      expect(rendered).not_to have_css('#phone-already-submitted-alert')
    end

    it 'does not mark any numbers as failed on the phone group by default' do
      expect(rendered).to have_css('.usa-phone-input-group[data-nds-phone]')
      expect(rendered).not_to have_css('.usa-phone-input-group[data-nds-phone-failed-numbers]')
    end

    context 'with countries limited to those supported for identity verification' do
      let(:allowed_countries) do
        PhoneNumberCapabilities::ADDRESS_IDENTITY_PROOFING_SUPPORTED_COUNTRY_CODES
      end

      before do
        @idv_form = Idv::PhoneForm.new(
          user: build_stubbed(:user),
          previous_params: nil,
          allowed_countries:,
        )
      end

      it 'offers only those countries' do
        options = Nokogiri::HTML(rendered)
          .css('input[type=radio][name$="[international_code]"]')
          .map { |radio| radio['value'] }
        expect(options).to match_array(allowed_countries)
      end
    end

    context 'with previously failed numbers' do
      before do
        @idv_form = Idv::PhoneForm.new(
          user: build_stubbed(:user),
          previous_params: nil,
          failed_phone_numbers: ['+12025550199'],
        )
      end

      it 'hands the failed numbers to the phone group so they cannot be resubmitted' do
        expect(rendered).to have_css(
          '.usa-phone-input-group[data-nds-phone-failed-numbers=\'["+12025550199"]\']',
        )
        group = Nokogiri::HTML(rendered).at_css('.usa-phone-input-group')
        messages = JSON.parse(group['data-nds-phone-messages'])
        expect(messages['failedNumber']).to eq(t('idv.messages.phone.failed_number.alert_text'))
      end
    end

    context 'gpo letter available' do
      let(:gpo_letter_available) { true }

      it 'offers verify by mail as a secondary action after an or separator' do
        expect(rendered).to have_css(
          '.auth__actions .separator + a.usa-button--secondary',
          text: t('nds.idv_phone.verify_by_mail'),
        )
      end
    end

    it 'sets the verification header progress' do
      rendered
      expect(view.content_for(:nds_header_progress)).to have_css(
        '.progress .progress__step[aria-current="step"]',
      )
    end

    it 'keeps the empty wait alert target out of the page stack (Figma 1040:17493)' do
      expect(rendered).to have_css('form .auth__form-page-body #form-steps-wait-alert')
    end

    context 'in the in-person proofing flow' do
      let(:step_indicator_steps) { Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS_IPP }

      it 'has no header progress (Figma 1040:17493)' do
        rendered
        expect(view.content_for(:nds_header_progress)).to be_blank
      end
    end
  end
end
