require 'rails_helper'

RSpec.describe 'Sign-in reCAPTCHA assessment' do
  it 'logs the failed sign-in once and returns HTTP 500 when Google rejects an invalid argument' do
    # Render unhandled exceptions as HTTP responses for this request.
    allow(Rails.application).to receive(:env_config).and_return(
      Rails.application.env_config.merge(
        'action_dispatch.show_exceptions' => :all,
        'action_dispatch.show_detailed_exceptions' => false,
      ),
    )
    allow(IdentityConfig.store).to receive(:recaptcha_mock_validator).and_return(false)
    allow(IdentityConfig.store).to receive(:sign_in_recaptcha_score_threshold).and_return(0.2)
    service = instance_double(RecaptchaService)
    error = Google::Cloud::InvalidArgumentError.new('invalid argument')
    allow(RecaptchaService).to receive(:new).and_return(service)
    allow(service).to receive(:create_assessment).and_raise(error)

    analytics = FakeAnalytics.new
    tracker = instance_spy(AttemptsApi::Tracker)
    allow_any_instance_of(Users::SessionsController).to receive(:analytics).and_return(analytics)
    allow_any_instance_of(Users::SessionsController).to receive(:attempts_api_tracker)
      .and_return(tracker)

    post new_user_session_path, params: {
      user: { email: 'test@example.com', password: 'password', recaptcha_token: 'token' },
    }

    expect(response).to have_http_status(:internal_server_error)
    expect(request.get_header('action_dispatch.exception')).to equal(error)
    expect(service).to have_received(:create_assessment).once
    expect(analytics).to have_logged_event(
      'Email and Password Authentication',
      hash_including(success: false, valid_captcha_result: false),
    ).once
    expect(tracker).to have_received(:login_email_and_password_auth)
      .with(email: 'test@example.com', success: false).once
  end
end
