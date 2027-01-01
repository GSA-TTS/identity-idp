require 'rails_helper'

RSpec.describe 'emails in the NDS UI', type: :request do
  let(:user) { create(:user, :fully_registered) }
  let(:nds_subject) do
    t('nds.user_mailer.reset_password_instructions.subject', app_name: APP_NAME)
  end
  let(:legacy_subject) do
    t('user_mailer.reset_password_instructions.subject', app_name: APP_NAME)
  end

  def request_password_reset
    post user_password_path, params: { password_reset_email_form: { email: user.email } }
    ActionMailer::Base.deliveries.last.subject
  end

  it 'sends the legacy email to a browser using the legacy UI' do
    expect(request_password_reset).to eq(legacy_subject)
  end

  it 'sends the NDS email to a browser using the NDS UI' do
    cookies[:nds_layout] = 'nds'

    expect(request_password_reset).to eq(nds_subject)
  end

  it 'sends the legacy email to a browser that opted out' do
    cookies[:nds_layout] = 'opt_out'

    expect(request_password_reset).to eq(legacy_subject)
  end

  it 'does not carry the choice over to the next request' do
    cookies[:nds_layout] = 'nds'
    request_password_reset
    cookies.delete('nds_layout')

    expect(request_password_reset).to eq(legacy_subject)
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
