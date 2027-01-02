require 'rails_helper'

RSpec.describe 'confirming a sign-up email address with a code' do
  include AbTestsHelper

  let(:email) { 'new.person@example.com' }
  let(:percent) { 100 }
  let(:analytics) { FakeAnalytics.new }

  before do
    allow(IdentityConfig.store).to receive(:sign_up_email_code_percent).and_return(percent)
    reload_ab_tests
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(analytics)
    allow(SignUpEmailCode).to receive(:generate).and_return('123456', '234567')
  end

  after do
    allow(IdentityConfig.store).to receive(:sign_up_email_code_percent).and_return(0)
    reload_ab_tests
  end

  def ask_for_email(address = email, resend: nil)
    post sign_up_register_path, params: {
      user: { email: address, terms_accepted: '1', resend: }.compact,
    }
    follow_redirect!
  end

  def submit_code(code)
    post sign_up_verify_email_path, params: { sign_up_email_code_form: { code: } }
  end

  def code_email_text
    t('user_mailer.email_confirmation_instructions.code_or_link')
  end

  def last_email_text
    Capybara.string(ActionMailer::Base.deliveries.last.html_part.body.to_s).text
  end

  def page_text
    Capybara.string(response.body).find('main').text.squish
  end

  def new_browser
    Array(cookies.to_hash.keys).each { |name| cookies.delete(name) }
    reset!
  end

  it 'continues sign-up in the same browser' do
    ask_for_email
    expect(last_email_text).to include('123456', code_email_text)
    expect(response.body).to include('sign_up_email_code_form[code]')

    submit_code('123456')

    token = EmailAddress.find_with_email(email).confirmation_token
    expect(response).to redirect_to(sign_up_enter_password_url(confirmation_token: token))
    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(analytics).to have_logged_event(
      :sign_up_email_code_submitted,
      success: true,
      user_id: EmailAddress.find_with_email(email).user.uuid,
    )
    expect(analytics).to have_logged_event(
      'User Registration: Email Confirmation',
      hash_including(success: true, confirmation_method: :code, same_browser: true),
    )
  end

  it 'does not sign the person in or confirm the address before a password is set' do
    ask_for_email
    submit_code('123456')

    expect(EmailAddress.find_with_email(email)).not_to be_confirmed
    get account_path
    expect(response).to redirect_to(root_url)
  end

  it 'works once' do
    ask_for_email
    submit_code('123456')
    submit_code('123456')

    expect(response).to redirect_to(sign_up_email_url)
  end

  it 'keeps the link working, and ends the code when the link is used' do
    ask_for_email
    token = EmailAddress.find_with_email(email).confirmation_token

    get sign_up_create_email_confirmation_path(confirmation_token: token)
    expect(response).to redirect_to(sign_up_enter_password_url(confirmation_token: token))

    submit_code('123456')
    expect(response).to redirect_to(sign_up_email_url)
  end

  it 'shows the page again after a reload or a wrong code' do
    ask_for_email
    get sign_up_verify_email_path
    expect(page_text).to include(email)

    submit_code('000000')
    expect(response).to have_http_status(:ok)
    expect(page_text).to include(email, t('two_factor_authentication.invalid_otp'))
    expect(analytics).to have_logged_event(
      :sign_up_email_code_submitted,
      hash_including(success: false, error_details: { code: { incorrect: true } }),
    )
  end

  it 'refuses an expired code' do
    ask_for_email
    travel_to(SignUpEmailCode.valid_for.from_now + 1.second) { submit_code('123456') }

    expect(page_text).to include(t('errors.sign_up_email_code.expired'))
  end

  it 'refuses the right code after too many wrong ones, also after a new email' do
    allow(IdentityConfig.store).to receive(:sign_up_email_code_max_attempts).and_return(2)
    ask_for_email
    2.times { submit_code('000000') }
    ask_for_email(resend: 'true')
    submit_code('234567')

    expect(page_text).to include(t('errors.sign_up_email_code.rate_limited'))
    expect(analytics).to have_logged_event(
      'Rate Limit Reached', limiter_type: :sign_up_email_code
    )
  end

  it 'accepts only the newest code' do
    ask_for_email
    ask_for_email(resend: 'true')

    submit_code('123456')
    expect(page_text).to include(t('two_factor_authentication.invalid_otp'))
    submit_code('234567')
    expect(response.location).to include(sign_up_enter_password_path)
  end

  it 'keeps the last code when too many emails were asked for and no new one was sent' do
    allow(IdentityConfig.store).to receive(:reg_unconfirmed_email_max_attempts).and_return(2)
    ask_for_email
    expect { ask_for_email }.not_to(change { ActionMailer::Base.deliveries.count })

    submit_code('123456')
    expect(response.location).to include(sign_up_enter_password_path)
  end

  it 'does not accept the code in a different browser' do
    ask_for_email
    new_browser
    submit_code('123456')

    expect(response).to redirect_to(sign_up_email_url)
  end

  it 'looks the same for an address that has an account, and sends it no code' do
    create(:user, :fully_registered, email: 'has.account@example.com')
    ask_for_email
    new_page = page_text.sub(email, '')
    submit_code('000000')
    new_error_page = page_text.sub(email, '')

    new_browser
    ask_for_email('has.account@example.com')
    expect(last_email_text).not_to include('123456', '234567', code_email_text)
    expect(page_text.sub('has.account@example.com', '')).to eq(new_page)
    submit_code('000000')
    expect(page_text.sub('has.account@example.com', '')).to eq(new_error_page)
  end

  it 'ignores a code of the wrong shape' do
    ask_for_email
    [{ sign_up_email_code_form: 'x' }, { sign_up_email_code_form: { code: ['123456'] } }, {}]
      .each do |params|
        post(sign_up_verify_email_path, params:)
        expect(page_text).to include(t('errors.messages.otp_format'))
      end
  end

  it 'sends someone whose account was finished elsewhere to sign in' do
    ask_for_email
    EmailAddress.find_with_email(email).tap do |email_address|
      email_address.update!(confirmed_at: Time.zone.now)
      email_address.user.update!(confirmed_at: Time.zone.now)
    end
    submit_code('123456')

    expect(response).to redirect_to(new_user_session_url)
  end

  context 'when the setting is off' do
    let(:percent) { 0 }

    it 'sends and shows no code' do
      ask_for_email

      expect(last_email_text).not_to include('123456', '234567', code_email_text)
      expect(response.body).not_to include('sign_up_email_code_form')
      submit_code('123456')
      expect(response).to redirect_to(sign_up_email_url)
    end
  end

  describe 'logging whether the link was opened in the browser that asked for it' do
    let(:percent) { 0 }

    def open_link
      token = EmailAddress.find_with_email(email).confirmation_token
      get sign_up_create_email_confirmation_path(confirmation_token: token)
    end

    def expect_same_browser(value)
      expect(analytics.events['User Registration: Email Confirmation'].last)
        .to include(success: true, confirmation_method: :link, same_browser: value)
    end

    it 'logs true in the same browser' do
      ask_for_email
      open_link
      expect_same_browser(true)
    end

    it 'logs true in the same browser after the session has ended' do
      ask_for_email
      cookies.delete(APPLICATION_SESSION_COOKIE_KEY)
      open_link
      expect_same_browser(true)
    end

    it 'logs false in a different browser, each time' do
      ask_for_email
      new_browser
      2.times do
        open_link
        expect_same_browser(false)
      end
    end

    it 'logs true in a second browser that asked for the email again' do
      ask_for_email
      new_browser
      ask_for_email
      open_link
      expect_same_browser(true)
    end
  end
end
