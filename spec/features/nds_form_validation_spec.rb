require 'rails_helper'

RSpec.feature 'NDS form validation', :js do
  before do
    allow(IdentityConfig.store).to receive(:ui_test_bucket_params_enabled).and_return(true)
    visit new_user_session_path(ui_test_bucket: 'nds')
  end

  let(:email_field) { find_field(t('account.index.email_short')) }
  let(:password_field) { find_field(t('account.index.password')) }
  let(:continue_button) { find_button(t('forms.buttons.continue')) }

  scenario 'the labels sit above the empty fields' do
    expect(page).to have_css(
      'label.usa-input__label--visible + .usa-input__shell input[type=email]',
      visible: true,
    )
    expect(page).to have_css(
      'label.usa-input__label--visible + .usa-input__shell input[type=password]',
      visible: true,
    )
    expect(page).not_to have_css('.usa-input__floating-label', visible: :all)
  end

  scenario 'the submit button is never disabled' do
    expect(continue_button).not_to be_disabled
    expect(continue_button['aria-disabled']).to be_nil

    email_field.fill_in(with: 'not-an-email')

    expect(continue_button).not_to be_disabled
  end

  scenario 'submitting empty fields shows each error and focuses the first field' do
    continue_button.click

    expect(page).to have_current_path(new_user_session_path, ignore_query: true)
    expect(page).to have_css('.usa-input__error--visible', count: 2)
    expect(email_field['aria-invalid']).to eq('true')
    expect(password_field['aria-invalid']).to eq('true')
    expect(page.evaluate_script('document.activeElement.id')).to eq(email_field['id'])
  end

  scenario 'pressing Enter in a field with an invalid value shows the errors' do
    email_field.fill_in(with: 'not-an-email')
    email_field.send_keys(:enter)

    expect(page).to have_css('.usa-input__error--visible', minimum: 1)
    expect(email_field['aria-invalid']).to eq('true')
    expect(page.evaluate_script('document.activeElement.id')).to eq(email_field['id'])
  end

  scenario 'pressing Enter with valid fields submits the form' do
    user = create(:user, :fully_registered)

    email_field.fill_in(with: user.email)
    password_field.fill_in(with: user.password)
    password_field.send_keys(:enter)

    expect(page).not_to have_current_path(new_user_session_path, ignore_query: true)
  end

  context 'on the identity verification welcome page' do
    before { visit test_nds_page_path(page: 'idv-welcome', ui_test_bucket: 'nds') }

    scenario 'submitting without consent shows an error and focuses the checkbox' do
      click_button t('doc_auth.buttons.continue')

      checkbox = find('#doc_auth_idv_consent_given', visible: :all)
      error = find('.usa-input__error--visible', text: t('forms.validation.required_checkbox'))
      expect(checkbox['aria-invalid']).to eq('true')
      expect(checkbox['aria-describedby'].split).to include(error['id'])
      expect(page.evaluate_script('document.activeElement.id')).to eq(checkbox['id'])

      find('label[for="doc_auth_idv_consent_given"]').click(x: 5, y: 5)

      expect(page).not_to have_css('.usa-input__error--visible')
    end
  end

  context 'on the identity verification address page' do
    before { visit test_nds_page_path(page: 'idv-address', ui_test_bucket: 'nds') }

    let(:state_field) { find_field(t('idv.form.state')) }
    let(:zipcode_field) { find_field(t('idv.form.zipcode')) }

    scenario 'an empty form shows an error on each required field' do
      click_button t('forms.buttons.continue')

      expect(page).to have_css('.usa-error-message', count: 4)
      expect(page).not_to have_content(t('components.input.errors.tel'))
      expect(state_field['aria-invalid']).to eq('true')
      expect(zipcode_field['aria-invalid']).to eq('true')
    end

    scenario 'a missing state moves focus to its visible field' do
      fill_in t('idv.form.address1'), with: '123 Main St'
      fill_in t('idv.form.city'), with: 'Arlington'
      click_button t('forms.buttons.continue')

      expect(page).to have_css('.usa-error-message', count: 2)
      expect(page.evaluate_script('document.activeElement.id')).to eq(state_field['id'])
    end

    scenario 'the ZIP code is masked and accepts 9 digits' do
      zipcode_field.send_keys('12345a6789')

      expect(zipcode_field.value).to eq('12345-6789')
      expect(page.evaluate_script('arguments[0].validity.valid', zipcode_field)).to eq(true)
    end
  end
end
