require 'rails_helper'

RSpec.describe 'shared/_account_recovery_pending_banner.html.erb' do
  let(:user) { create(:user, :fully_registered) }
  let(:banner) { t('account_recovery.pending.mfa_banner', app_name: APP_NAME) }

  subject(:rendered) { render partial: 'shared/account_recovery_pending_banner' }

  before do
    allow(view).to receive(:current_user).and_return(user)
    allow(view).to receive(:user_fully_authenticated?).and_return(false)
  end

  it 'tells a user with an unredeemed request that authenticating cancels it' do
    create(:account_recovery_request, :waiting, user: user)

    expect(rendered).to have_css('.usa-alert--info', text: banner)
  end

  # Authenticating no longer cancels the request once the emailed link is opened.
  it 'renders nothing once the recovery link has been opened' do
    create(:account_recovery_request, :link_verified, user: user)

    expect(rendered).to be_blank
  end

  it 'renders nothing without a recovery request' do
    expect(rendered).to be_blank
  end
end
