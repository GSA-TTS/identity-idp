require 'rails_helper'

RSpec.describe 'idv/in_person/state_id/show.html.erb' do
  let(:pii) { {} }
  let(:form) { Idv::StateIdForm.new(pii) }
  let(:parsed_dob) { Date.new(1970, 1, 1) }
  let(:parsed_expiration) { Time.zone.today + 1.year }
  let(:presenter) { Idv::InPerson::UspsFormPresenter.new }
  let(:expiration_option) { nil }
  let(:expiration_edge_cases_enabled) { false }
  let(:updating_state_id) { true }

  before do
    allow(view).to receive(:nds_layout?).and_return(false)
    allow(view).to receive(:url_for).and_return('https://example.com/')
    assign(:presenter, presenter)
  end

  subject(:render_template) do
    render template: 'idv/in_person/state_id/show',
           locals: {
             back_path: '/verify/back',
             updating_state_id:,
             form: form,
             pii: pii,
             parsed_dob: parsed_dob,
             parsed_expiration: parsed_expiration,
             expiration_option: expiration_option,
             expiration_edge_cases_enabled: expiration_edge_cases_enabled,
           }
  end

  it 'has a localized title' do
    expect(view).to receive(:title=).with(t('in_person_proofing.headings.update_state_id'))

    render_template
  end

  context 'in the default layout' do
    it 'does not render the NDS form-page card' do
      render_template

      expect(rendered).to_not have_selector('.auth--form-page')
    end

    it 'identifies the purpose of the name and ID address fields (WCAG 1.3.5)' do
      render_template

      {
        'identity_doc[first_name]' => 'given-name',
        'identity_doc[last_name]' => 'family-name',
        'identity_doc[identity_doc_address1]' => 'address-line1',
        'identity_doc[identity_doc_address2]' => 'address-line2',
        'identity_doc[identity_doc_city]' => 'address-level2',
        'identity_doc[identity_doc_address_state]' => 'address-level1',
        'identity_doc[identity_doc_zipcode]' => 'postal-code',
      }.each do |name, token|
        expect(rendered).to have_css("[name='#{name}'][autocomplete='#{token}']")
      end
    end

    it 'renders state ID hint text with correct screenreader tags', aggregate_failures: true do
      render_template

      doc = Nokogiri::HTML(rendered)

      jurisdiction_extras = doc.at_css('.jurisdiction-extras')

      all_hints = jurisdiction_extras.css('[data-state]')
      shown = jurisdiction_extras.css('[data-state]:not(.display-none)')
      hidden = jurisdiction_extras.css('[data-state].display-none')

      expect(shown.size).to eq(1), 'only shows one hint'
      expect(shown.size + hidden.size).to eq(all_hints.size)

      default_hint = jurisdiction_extras.at_css('[data-state=default]')
      default_hint_screenreader_tags = default_hint.css('.usa-sr-only')
      *first, last = default_hint_screenreader_tags.map(&:text)
      expect(first).to all end_with(',')
      expect(last).to_not end_with(',')
    end

    context 'when the expiration edge cases feature is enabled (LG-17733)' do
      let(:expiration_edge_cases_enabled) { true }
      let(:expiration_option) { nil }

      it 'renders the always-visible date inputs and the non-date radio options' do
        render_template

        doc = Nokogiri::HTML(rendered)

        month_input = '.expiration-date-inputs input[name="identity_doc[id_expiration][month]"]'
        expect(doc.at_css(month_input)).to be_present
        expect(rendered).to include(
          I18n.t('in_person_proofing.form.state_id.expiration_date_options.military'),
        )
        expect(rendered).to include(
          I18n.t('in_person_proofing.form.state_id.expiration_date_options.indefinite'),
        )
        expect(rendered).to include(
          I18n.t('in_person_proofing.form.state_id.expiration_date_options.other'),
        )
      end
    end

    context 'when the expiration edge cases feature is disabled' do
      let(:expiration_edge_cases_enabled) { false }

      it 'does not render the expiration date radio options' do
        render_template

        expect(rendered).to_not include(
          I18n.t('in_person_proofing.form.state_id.expiration_date_options.military'),
        )
      end
    end
  end

  context 'in the NDS layout' do
    let(:updating_state_id) { false }

    before do
      allow(view).to receive(:nds_layout?).and_return(true)
      allow(view).to receive(:user_signing_up?).and_return(false)
    end

    it 'renders the form-page card with the state ID heading and intro' do
      render_template

      expect(rendered).to have_selector('section.auth.auth--form-page')
      expect(rendered).to have_css(
        'h1',
        text: t('in_person_proofing.headings.state_id_milestone_2'),
      )
      expect(rendered).to have_content(t('nds.in_person_state_id.intro'))
      expect(rendered).to have_css(
        '.usa-alert--info .usa-alert__heading',
        text: t('nds.in_person_state_id.alert_heading'),
      )
      expect(rendered).to have_content(t('nds.in_person_state_id.alert_text'))
    end

    it 'lays out the dates, radios and ID address like the DS' do
      render_template

      expect(rendered).to have_css('lg-nds-date-field .date-fields', count: 2)
      expect(rendered).to have_css('lg-nds-date-field [data-nds-date-single]', count: 2)
      expect(rendered).to have_css(
        '[data-nds-date-single] input[autocomplete="bday"]',
        visible: :all,
        count: 1,
      )
      expect(rendered).to have_css(
        '[data-nds-date-single] input[autocomplete="off"]',
        visible: :all,
        count: 1,
      )
      expect(rendered).to have_css(
        '[data-nds-floating-select] .usa-combo-box[data-select-only] select',
        count: 2,
      )
      expect(rendered).not_to have_css('.usa-memorable-date')
      expect(rendered).to have_css(
        'fieldset.usa-fieldset .radio-group .radio input.radio__input',
      )
      expect(rendered).not_to have_css('.usa-radio__input--bordered')

      fields = Capybara.string(rendered).all(
        '[name^="identity_doc[identity_doc_"]', visible: :all
      ).map { |field| field[:name] }
      expect(fields).to eq(
        %w[address1 address2 city address_state zipcode].map do |name|
          "identity_doc[identity_doc_#{name}]"
        end,
      )
    end

    it 'shows no progress stepper, as in Figma' do
      render_template

      # Product Flows' Verify In Person screens have no progress stepper in the header.
      expect(view.content_for?(:nds_header_progress)).to be(false)
    end

    it 'puts the same fields to the same path under the identity_doc param' do
      render_template

      expect(rendered).to have_css(
        'form[action="https://example.com/"]:not([data-nds-submit-gate]) ' \
        'input[name="_method"][value="put"]',
        visible: :all,
      )
      %w[
        first_name last_name id_number identity_doc_address1
        identity_doc_city identity_doc_zipcode
      ].each do |field|
        expect(rendered).to have_field("identity_doc[#{field}]")
      end
      expect(rendered).to have_select('identity_doc[state_id_jurisdiction]')
      expect(rendered).to have_select('identity_doc[identity_doc_address_state]')
      %w[month day year].each do |part|
        expect(rendered).to have_field("identity_doc[dob][#{part}]")
        expect(rendered).to have_field("identity_doc[id_expiration][#{part}]")
      end
      expect(rendered).to have_field(
        t('in_person_proofing.form.state_id.id_type_drivers_license'),
        type: :radio,
      )
      expect(rendered).to have_field(
        t('nds.in_person_state_id.address_matches'),
        type: :radio,
      )
      expect(rendered).to have_css('.jurisdiction-state-selector')
      expect(rendered).to have_css('.address-state-selector')
      expect(rendered).to have_field('identity_doc[identity_doc_address2]')
    end

    it 'identifies the purpose of the name and ID address fields (WCAG 1.3.5)' do
      render_template

      {
        'identity_doc[first_name]' => 'given-name',
        'identity_doc[last_name]' => 'family-name',
        'identity_doc[identity_doc_address1]' => 'address-line1',
        'identity_doc[identity_doc_address2]' => 'address-line2',
        'identity_doc[identity_doc_city]' => 'address-level2',
        'identity_doc[identity_doc_address_state]' => 'address-level1',
        'identity_doc[identity_doc_zipcode]' => 'postal-code',
      }.each do |name, token|
        expect(rendered).to have_css("[name='#{name}'][autocomplete='#{token}']")
      end
    end

    it 'links the accepted ID alert to the help center' do
      render_template

      expect(rendered).to have_css('.usa-alert--with-action')
      expect(rendered).to have_link(
        t('nds.otp_verification.learn_more'),
        href: help_center_redirect_url(
          category: 'verify-your-identity',
          article: 'accepted-identification-documents',
        ),
      )
    end

    it 'renders only Continue, as in Figma' do
      render_template

      expect(rendered).to have_button(t('forms.buttons.continue'))
      expect(rendered).not_to have_link(
        t('links.cancel'),
        href: idv_cancel_path(step: 'state_id'),
      )
    end

    it 'omits the hints Figma omits' do
      render_template

      expect(rendered).not_to have_content(t('in_person_proofing.form.state_id.dob_hint'))
      expect(rendered).not_to have_content(
        t('in_person_proofing.form.state_id.expiration_date_hint'),
      )
      expect(rendered).not_to have_content(
        t('in_person_proofing.form.state_id.state_id_jurisdiction_hint'),
      )
      expect(rendered).not_to have_css('#identity_doc_id_number_hint')
      expect(rendered).not_to have_css('.jurisdiction-extras')
    end

    it 'preselects driver’s license when no ID type is saved' do
      render_template

      expect(rendered).to have_css(
        "input[name='identity_doc[asserted_id_type]']" \
        "[value='#{Idp::Constants::DocumentTypes::DRIVERS_LICENSE}'][checked]",
      )
      expect(rendered).to have_css(
        "input[name='identity_doc[asserted_id_type]'][checked]",
        count: 1,
      )
    end

    it 'renders a tertiary Back button under Continue' do
      render_template

      expect(rendered).to have_css(
        "a.usa-button.usa-button--tertiary[href='/verify/back']",
        text: t('forms.buttons.back'),
      )
    end

    it 'preselects living at the ID address when no answer is saved' do
      render_template

      expect(rendered).to have_css(
        "input[name='identity_doc[ipp_current_address_matches_id]'][value='true'][checked]",
      )
      expect(rendered).to have_css(
        "input[name='identity_doc[ipp_current_address_matches_id]'][checked]",
        count: 1,
      )
    end

    it 'keeps the address question as the visually hidden radio group legend' do
      render_template

      expect(rendered).to have_css(
        'fieldset legend.usa-sr-only',
        text: t('in_person_proofing.form.state_id.current_address_matches_id'),
      )
    end

    it 'groups the ID address heading 16px above its fields' do
      render_template

      expect(rendered).to have_css(
        '.form > .stack--gap-16 > h2.heading-s + .stack #identity_doc_identity_doc_address1',
      )
    end

    context 'when updating the state ID' do
      let(:updating_state_id) { true }

      it 'renders the update heading and only Update, as in Figma' do
        render_template

        expect(rendered).to have_css('h1', text: t('in_person_proofing.headings.update_state_id'))
        expect(rendered).to have_button(t('forms.buttons.submit.update'))
        expect(rendered).not_to have_link(
          t('forms.buttons.back'),
          href: idv_in_person_verify_info_path,
        )
      end
    end

    context 'with saved PII' do
      let(:pii) do
        Idp::Constants::MOCK_IPP_APPLICANT.merge(
          state_id_jurisdiction: 'VA',
          asserted_id_type: Idp::Constants::DocumentTypes::STATE_ID_CARD,
          ipp_current_address_matches_id: false,
        )
      end

      it 'prefills the fields' do
        render_template

        expect(rendered).to have_field('identity_doc[first_name]', with: 'FAKEY')
        expect(rendered).to have_field('identity_doc[id_number]', with: '1111111111111')
        expect(rendered).to have_select('identity_doc[state_id_jurisdiction]', selected: 'Virginia')
        expect(rendered).to have_checked_field(
          t('in_person_proofing.form.state_id.id_type_state_id'),
        )
        expect(rendered).to have_checked_field(
          t('nds.in_person_state_id.address_different'),
        )
      end
    end

    context 'when the expiration edge cases feature is enabled' do
      let(:expiration_edge_cases_enabled) { true }
      let(:expiration_option) { Idv::StateIdForm::EXPIRATION_MILITARY }

      let(:parsed_expiration) { nil }

      it 'swaps the date for a reason select when the saved option has no date' do
        render_template

        expect(rendered).to have_checked_field(t('nds.in_person_state_id.no_expiration_date'))
        expect(rendered).to have_css(
          'fieldset[data-nds-expiration-date][hidden][disabled]',
          visible: :all,
        )
        expect(rendered).to have_css(
          'fieldset[data-nds-expiration-reason]:not([hidden]):not([disabled])',
        )
        expect(rendered).to have_select(
          t('nds.in_person_state_id.expiration_shown'),
          selected: t('in_person_proofing.form.state_id.expiration_date_options.military'),
        )
        expect(rendered).not_to have_field(
          t('in_person_proofing.form.state_id.expiration_date_options.military'),
          type: :radio,
        )
      end

      context 'without a saved option' do
        let(:expiration_option) { nil }
        let(:parsed_expiration) { Time.zone.today + 1.year }

        it 'shows the date and hides the reason select' do
          render_template

          expect(rendered).to have_unchecked_field(t('nds.in_person_state_id.no_expiration_date'))
          expect(rendered).to have_css('fieldset[data-nds-expiration-date]:not([hidden])')
          expect(rendered).to have_css(
            'fieldset[data-nds-expiration-reason][hidden][disabled]',
            visible: :all,
          )
        end
      end
    end

    context 'with a server-side field error' do
      before do
        form.errors.add(:first_name, 'Unsupported characters')
      end

      it 'shows the error on the field' do
        render_template

        expect(rendered).to have_css('.usa-input__error--visible', text: 'Unsupported characters')
      end
    end

    it 'labels both state selects visibly with a select prompt' do
      render_template

      expect(rendered).to have_css(
        'label.usa-label[for="identity_doc_state_id_jurisdiction"]',
        text: t('in_person_proofing.form.state_id.state_id_jurisdiction'),
      )
      expect(rendered).to have_css(
        'label.usa-label[for="identity_doc_identity_doc_address_state"]',
        text: t('in_person_proofing.form.state_id.identity_doc_address_state'),
      )
      expect(rendered).to have_css(
        '#identity_doc_state_id_jurisdiction option[value=""]',
        text: t('in_person_proofing.form.state_id.state_id_jurisdiction_prompt'),
      )
    end

    context 'with server-side errors on selects and radios' do
      before do
        form.errors.add(:state_id_jurisdiction, 'Pick a state')
        form.errors.add(:asserted_id_type, 'Pick an ID type')
      end

      it 'ties each error to its control' do
        render_template

        expect(rendered).to have_css(
          'select#identity_doc_state_id_jurisdiction[aria-invalid="true"]' \
          '[aria-describedby="identity_doc_state_id_jurisdiction_error"]',
        )
        expect(rendered).to have_css(
          '#identity_doc_state_id_jurisdiction_error.usa-error-message',
          text: 'Pick a state',
        )
        expect(rendered).to have_css(
          'input[name="identity_doc[asserted_id_type]"][aria-invalid="true"]' \
          '[aria-describedby="identity_doc_asserted_id_type_error"]',
          count: 2,
        )
        expect(rendered).to have_css(
          '#identity_doc_asserted_id_type_error',
          text: 'Pick an ID type',
        )
      end
    end
  end
end
