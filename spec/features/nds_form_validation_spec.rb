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
end
