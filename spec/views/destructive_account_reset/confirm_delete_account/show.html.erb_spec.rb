require 'rails_helper'

RSpec.describe 'destructive_account_reset/confirm_delete_account/show.html.erb' do
  let(:email) { 'foo@bar.com' }

  before do
    allow(view).to receive(:email).and_return(email)
    allow(view).to receive(:nds_layout?).and_return(false)
  end

  it 'has a localized title' do
    expect(view).to receive(:title=).with(
      t('destructive_account_reset.confirm_delete_account.title'),
    )

    render
  end

  it 'contains the user email' do
    session[:email] = email

    render

    expect(rendered).to have_content(email)
  end

  it 'contains link to create a new account' do
    render

    expect(rendered).to have_link(
      t('destructive_account_reset.confirm_delete_account.link_text', app_name: APP_NAME),
      href: sign_up_email_path,
    )
  end

  it 'does not render the NDS form-page card' do
    render
    expect(rendered).not_to have_selector('.auth--form-page')
  end

  it 'sets a browser title that matches the NDS heading in the NDS layout' do
    allow(view).to receive(:nds_layout?).and_return(true)
    expect(view).to receive(:title=).once.with(
      t('nds.destructive_account_reset.confirm_delete_account.heading'),
    )

    render
  end

  context 'in the NDS layout' do
    before do
      allow(view).to receive(:nds_layout?).and_return(true)
      render
    end

    it 'renders the DS status page with the error icon and account deleted heading' do
      expect(rendered).to have_selector('section.status-page')
      expect(rendered).to have_css(
        '.status-page > .status-page__media.nds-status-icon.nds-status-icon--error',
      )
      expect(rendered).to have_css('h1', count: 1)
      expect(rendered).to have_css(
        '.status-page > h1.status-page__heading',
        text: t('nds.destructive_account_reset.confirm_delete_account.heading'),
      )
    end

    it 'renders the divider and the deleted email' do
      expect(rendered).to have_css('.status-page > hr.status-page__rule.divider')
      expect(rendered).to have_css(
        '.status-page__body.copy.copy--muted p strong', text: email
      )
    end

    it 'links to create a new account from the primary action' do
      expect(rendered).to have_css(
        ".status-page > .actions a.usa-button[href='#{sign_up_email_path}']",
        text: t('nds.destructive_account_reset.confirm_delete_account.create_account'),
      )
    end
  end
end
