require 'rails_helper'

RSpec.describe 'emails in the NDS UI', type: :request do
  let(:user) { create(:user, :fully_registered) }
  let(:email) { user.email }
  let(:nds_subject) { t('nds.user_mailer.reset_password_instructions.subject', app_name: APP_NAME) }
  let(:legacy_subject) { t('user_mailer.reset_password_instructions.subject', app_name: APP_NAME) }

  def request_password_reset
    post user_password_path, params: { password_reset_email_form: { email: } }
    ActionMailer::Base.deliveries.last.subject
  end

  # As after an earlier visit from an allowlisted service provider
  def use_nds_ui
    allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
      .and_return(['urn:gov:gsa:openidconnect:sp:allowed'])
    cookies[:nds_layout] = 'nds'
  end

  it 'sends the legacy email to a browser using the legacy UI' do
    expect(request_password_reset).to eq(legacy_subject)
  end

  it 'sends the NDS email to a browser using the NDS UI' do
    use_nds_ui

    expect(request_password_reset).to eq(nds_subject)
  end

  it 'sends the legacy email to a browser that opted out' do
    use_nds_ui
    cookies[:nds_layout] = 'opt_out'

    expect(request_password_reset).to eq(legacy_subject)
  end

  it 'does not carry the choice over to the next request' do
    use_nds_ui
    expect(request_password_reset).to eq(nds_subject)
    cookies.delete('nds_layout')

    expect(request_password_reset).to eq(legacy_subject)
  end

  context 'when everyone gets the NDS UI' do
    before do
      allow(IdentityConfig.store).to receive(:nds_look_and_feel_enabled).and_return(true)
    end

    it 'sends the NDS email' do
      expect(request_password_reset).to eq(nds_subject)
    end

    it 'sends the legacy email to a browser that opted out' do
      cookies[:nds_layout] = 'opt_out'

      expect(request_password_reset).to eq(legacy_subject)
    end
  end

  context 'when there is no account for the email address' do
    let(:email) { 'unknown@example.com' }

    it 'sends the NDS email to a browser using the NDS UI' do
      use_nds_ui

      expect(request_password_reset).to eq(
        t('nds.anonymous_mailer.password_reset_missing_user.subject', app_name: APP_NAME),
      )
    end
  end

  context 'with an allowlisted service provider' do
    before do
      allow(IdentityConfig.store).to receive(:nds_look_and_feel_allowed_sp_issuers)
        .and_return(['http://localhost:3000'])
      allow_any_instance_of(ApplicationController).to receive(:current_sp)
        .and_return(ServiceProvider.find_by(issuer: 'http://localhost:3000'))
    end

    it 'sends the NDS email without moving the browser to the NDS UI' do
      expect(request_password_reset).to eq(nds_subject)
      expect(response).to be_redirect
      expect(response.cookies).not_to include('nds_layout')
    end
  end
end
