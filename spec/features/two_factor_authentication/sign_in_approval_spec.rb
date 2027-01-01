require 'rails_helper'
require 'axe-rspec'

RSpec.feature 'Approving a sign-in on a computer from the phone' do
  let(:user) { create(:user, :fully_registered, sign_in_approval_enabled_at: Time.zone.now) }
  let!(:passkey) { FakePasskey.new(user:) }

  before do
    allow(IdentityConfig.store).to receive(:sign_in_approval_enabled).and_return(true)
  end

  def approval_request
    user.sign_in_approval_requests.pending.first
  end

  def choose_to_approve_on_phone
    sign_in_user(user)
    visit login_two_factor_options_path
    select_2fa_option('sign_in_approval')
    expect(page).to have_content(
      t('two_factor_authentication.sign_in_approval.instructions', app_name: APP_NAME),
    )
  end

  # What the person does on the phone with the number that the computer shows
  def approve_on_phone
    number = page.find('[aria-hidden="true"]', text: /\A\d{3} \d{3}\z/).text.delete(' ')
    result = SignInApprovalForm.new(
      user:,
      approval_request:,
      number:,
      protocol: 'http://',
      **passkey.assertion(challenge: approval_request.webauthn_challenge),
    ).submit
    expect(result.success?).to eq(true)
  end

  scenario 'the computer signs in by itself', :js do
    choose_to_approve_on_phone
    expect_page_to_have_no_accessibility_violations(page)

    approve_on_phone

    expect(page).to have_current_path(account_path, wait: 15)
  end

  scenario 'the computer says so when the phone denies the sign-in', :js do
    choose_to_approve_on_phone

    approval_request.deny!

    expect(page).to have_content(
      t('two_factor_authentication.sign_in_approval.denied'),
      wait: 15,
    )
    expect(page).to have_current_path(login_two_factor_options_path)
  end

  scenario 'the person continues without JavaScript' do
    choose_to_approve_on_phone

    click_on t('forms.buttons.continue')
    expect(page).to have_content(t('two_factor_authentication.sign_in_approval.still_waiting'))

    approve_on_phone
    click_on t('forms.buttons.continue')
    expect(page).to have_current_path(account_path)
  end

  scenario 'the person chooses another method' do
    choose_to_approve_on_phone

    click_on t('two_factor_authentication.login_options_link_text')

    expect(page).to have_current_path(login_two_factor_options_path)
    expect(approval_request).to be_nil
  end
end
