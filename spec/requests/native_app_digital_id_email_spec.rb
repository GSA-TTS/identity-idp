require 'rails_helper'

# Someone whose account was made from an ID they showed in the native app has no email address. An
# agency is given one with every sign-in, so they add one before they go on to an agency.
RSpec.describe 'native app digital ID email address' do
  include NativeAppDigitalIdSessionHelper
  include NativeAppClientHelper
  include OidcAuthHelper

  let(:email) { 'new-person@example.com' }
  let(:agency_request) { openid_connect_authorize_path(ial1_params) }
  let(:sp) { ServiceProvider.find_by(issuer: OidcAuthHelper::OIDC_IAL1_ISSUER) }

  around { |example| with_csrf_protection(&example) }

  before do
    turn_on_digital_id_sessions(
      native_app_page_json_enabled: true,
      passport_chip_passkey_enabled: true,
      openid_connect_redirect: 'server_side',
    )
    uuid = start_digital_id_session
    send_passport_chip_read(uuid)
    add_passkey(uuid)
    expect(controller.current_user.email_addresses).to be_empty
  end

  after { expect(app_pages_seen.compact).to be_empty }

  def add_email_address
    expect(app_page).to include('screen' => 'add_email', 'path' => '/add/email')
    app_submit(app_form(containing: { type: 'email' }), { { type: 'email' } => email })
    expect(app_page).to include('screen' => 'add_email_sent', 'path' => '/add/email/verify_email')
  end

  def emailed_link
    body = ActionMailer::Base.deliveries.last.html_part.body.to_s
    URI.parse(CGI.unescapeHTML(body[/href="([^"]*confirmation_token[^"]*)"/, 1]))
  end

  def accept_rules_of_use
    expect(app_page['path']).to eq('/rules_of_use')
    app_submit(app_form(containing: { type: 'checkbox' }), { { type: 'checkbox' } => true })
  end

  # @return [String, nil] the email address that the agency is given for this sign-in
  def agree_to_share
    expect(app_page['screen']).to eq('completed')
    form = app_form(action: '/sign_up/completed')
    post form['action'], params: form['fields'].to_h { |field| field.values_at('name', 'value') }
    follow_redirect! while response.redirect? && URI.parse(response.location).host == host
    expect(response.location).to start_with(ial1_params[:redirect_uri])
    code = Rack::Utils.parse_query(URI.parse(response.location).query)['code']
    identity = ServiceProviderIdentity.find_by!(session_uuid: code)
    OpenidConnectUserInfoPresenter.new(identity).user_info[:email]
  end

  it 'asks for an email address, then goes on to the agency with it' do
    app_open(agency_request)
    expect(app_body_text).to include(
      t('email_addresses.add.before_sp', sp_name: sp.friendly_name),
    )
    add_email_address
    expect(NativeAppAssociationPresenter::APP_LINK_PATHS).to include(emailed_link.path)

    app_open(emailed_link.request_uri)
    accept_rules_of_use
    expect(agree_to_share).to eq(email)
  end

  it 'goes on when the link was opened in another browser' do
    app_open(agency_request)
    add_email_address
    open_session do |browser|
      browser.get(emailed_link.request_uri)
      browser.follow_redirect!
      browser.assert_select('.usa-alert', text: t('devise.confirmations.confirmed_but_sign_in'))
    end

    app_open('/add/email/verify_email')
    accept_rules_of_use
    expect(agree_to_share).to eq(email)
  end

  it 'gives the agency nothing until the address is confirmed' do
    app_open(agency_request)
    add_email_address

    [agency_request, '/sign_up/completed'].each do |path|
      app_open(path)
      expect(app_page['screen']).to eq('add_email')
    end
    expect(ServiceProviderIdentity.count).to eq(0)
  end

  it 'lets the person go back to the agency without one' do
    app_open(agency_request)

    get app_link(t('links.back_to_sp', sp: sp.friendly_name))['href']
    expect(response).to redirect_to(%r{\A#{sp.return_to_sp_url}|\A#{ial1_params[:redirect_uri]}})
  end

  it 'does not need one to add an authentication app' do
    app_open('/authenticator_setup')
    link = URI.parse(app_link(t('two_factor_authentication.login_options.auth_app'))['href'])
    expect(link.path).to eq("/#{APP_NAME}:#{APP_NAME}")

    code = generate_totp_code(Rack::Utils.parse_query(link.query)['secret'])
    app_submit(
      app_form(action: '/authenticator_setup'),
      { { name: 'name' } => 'My phone', { name: 'code' } => code },
    )
    expect(controller.current_user.auth_app_configurations.map(&:name)).to eq(['My phone'])
  end

  it 'adds one from the account page when no agency is waiting' do
    app_open('/account')
    expect(app_page['data']).not_to have_key('email')
    expect(app_page['links'].map { |link| URI.parse(link['href']).path }).to include('/add/email')

    app_open('/add/email')
    add_email_address
    app_open(emailed_link.request_uri)
    accept_rules_of_use
    expect(app_page).to include('screen' => 'account', 'data' => include('email' => email))
  end
end
