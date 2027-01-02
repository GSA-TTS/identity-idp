require 'rails_helper'

RSpec.describe 'idv/verify_info/show.html.erb' do
  include Devise::Test::ControllerHelpers

  let(:nds_layout) { false }
  let(:pii) { Idp::Constants::MOCK_IDV_APPLICANT.dup }
  let(:ssn) { '900-12-1234' }
  let(:itin) { false }

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
    allow(view).to receive(:user_signing_up?).and_return(false)
    @pii = pii
    @ssn = ssn
    @itin = itin
    @step_indicator_steps = Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS
    @had_barcode_read_failure = false
    render
  end

  it 'renders the legacy heading and submit' do
    expect(rendered).to have_css('h1', text: t('headings.verify'))
    expect(rendered).to have_button(t('forms.buttons.submit.default'))
  end

  it 'renders the SSN label and toggle' do
    expect(rendered).to have_content(t('idv.form.ssn'))
    expect(rendered).to have_css('label.usa-checkbox__label', text: t('forms.ssn.show'))
    expect(rendered).not_to have_content(t('idv.form.itin_label'))
  end

  context 'when an ITIN was submitted' do
    let(:itin) { true }

    it 'renders the ITIN label and toggle' do
      expect(rendered).to have_content(t('idv.form.itin_label'))
      expect(rendered).to have_css('label.usa-checkbox__label', text: t('forms.itin.show'))
      expect(rendered).not_to have_content(t('forms.ssn.show'))
    end

    it 'names the ITIN in the label of its update link' do
      expect(rendered).to have_css(
        "a[href='#{idv_ssn_url}'][aria-label='#{t('idv.buttons.change_itin_label')}']",
        text: t('idv.buttons.change_label'),
      )
      expect(rendered).not_to have_css("[aria-label='#{t('idv.buttons.change_ssn_label')}']")
    end
  end

  context 'in the NDS layout' do
    let(:nds_layout) { true }

    it 'renders the review card with labeled rows and edit actions' do
      expect(rendered).to have_css('.auth--form-page h1', text: t('headings.verify'))
      expect(rendered).to have_css('.card--elevated .nds-summary__row', count: 6)
      expect(rendered).to have_css('.nds-summary__label', text: t('nds.verify_info.address'))
      expect(rendered).to have_link(t('forms.buttons.edit'), href: idv_address_url)
      expect(rendered).to have_link(t('forms.buttons.edit'), href: idv_ssn_url)
      expect(rendered).to have_css(
        '.card--elevated:not(.card--compact) ' \
        '.nds-summary__action a.usa-button--tertiary.usa-button--md',
        count: 2,
      )
    end

    it 'renders a tertiary Cancel below Continue' do
      expect(rendered).to have_css(
        ".auth__actions a.usa-button--tertiary[href='#{idv_cancel_path(step: 'verify')}']",
        text: t('links.cancel'),
      )
    end

    it 'puts the verification error target in the alert slot above the heading' do
      expect(rendered).to have_css(
        'section.auth--form-page > #form-steps-wait-alert + .auth__header',
        visible: :all,
      )
    end

    it 'masks the SSN to the last four digits with a reveal toggle' do
      expect(rendered).to have_css('.masked-text .masked-text__concealed', text: '•••-••-1234')
      expect(rendered).to have_css(
        '.masked-text .masked-text__revealed', text: ssn,
                                               visible: :all
      )
      expect(rendered).to have_css(
        '.masked-text input.masked-text__toggle[type=checkbox]:not([checked])',
      )
    end

    it 'renders the SSN label and toggle' do
      expect(rendered).to have_css('.nds-summary__label', text: t('idv.form.ssn'))
      expect(rendered).to have_css(
        '.masked-text label.masked-text__icon-toggle .usa-sr-only',
        text: t('forms.ssn.show'),
      )
    end

    context 'when an ITIN was submitted' do
      let(:itin) { true }

      it 'renders the ITIN label and toggle' do
        expect(rendered).to have_css('.nds-summary__label', text: t('idv.form.itin_label'))
        expect(rendered).to have_css(
          '.masked-text label.masked-text__icon-toggle .usa-sr-only',
          text: t('forms.itin.show'),
        )
        expect(rendered).not_to have_css('.nds-summary__label', text: t('idv.form.ssn'))
      end

      it 'names the ITIN in the label of its edit link' do
        expect(rendered).to have_css(
          "a[href='#{idv_ssn_url}'][aria-label='#{t('idv.buttons.change_itin_label')}']",
          text: t('forms.buttons.edit'),
        )
        expect(rendered).not_to have_css("[aria-label='#{t('idv.buttons.change_ssn_label')}']")
      end
    end

    context 'with a resolution warning from the session error page' do
      let(:resolution_warning_stepdown) { false }
      let(:sp_name) { 'Example SP' }

      before do
        allow(view).to receive(:decorated_sp_session)
          .and_return(instance_double(ServiceProviderSession, sp_name:))
        @resolution_warning = 'sessions'
        @resolution_warning_attempts = resolution_warning_stepdown ? 1 : 3
        @resolution_warning_stepdown = resolution_warning_stepdown
        render
      end

      it 'shows the remaining attempts in the alert' do
        expect(rendered).to have_css(
          '.usa-alert__callout',
          text: t('idv.warning.sessions.attempts_remaining', count: 3),
        )
      end

      context 'after a failure counted toward stepping down' do
        let(:resolution_warning_stepdown) { true }

        it 'shows the stepdown attempts copy in the alert' do
          expect(rendered).to have_css(
            '.usa-alert__callout',
            text: strip_tags(t('idv.failure.sessions.stepdown_attempts_html', sp_name:)),
          )
          expect(rendered).not_to have_content(
            t('idv.warning.sessions.attempts_remaining', count: 1),
          )
        end
      end
    end

    it 'keeps the form-steps-wait continue button' do
      expect(rendered).to have_css(
        'form[data-form-steps-wait] button',
        text: t('forms.buttons.continue'),
      )
    end

    it 'sets the verification header progress' do
      expect(view.content_for(:nds_header_progress)).to have_css(
        '.progress .progress__step[aria-current="step"]',
      )
    end
  end
end
