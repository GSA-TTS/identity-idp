require 'rails_helper'

# Someone opens the native app with no website behind them and no account, and shows a wallet ID or
# reads their passport.
RSpec.describe 'native app digital ID session' do
  include NativeAppDigitalIdSessionHelper

  let(:settings) { {} }

  around { |example| with_csrf_protection(&example) }

  before { turn_on_digital_id_sessions(**settings) }

  def capture_session(uuid)
    DocumentCaptureSession.find_by!(uuid:)
  end

  it 'makes an account from a wallet ID' do
    uuid = start_digital_id_session

    expect(response.parsed_body['expires_in']).to eq(900)
    expect(capture_session(uuid).user).to be_nil
    expect(present_wallet_mdl(uuid)).to eq('verified' => true, 'account' => 'new')
    expect(capture_session(uuid).load_result).to have_attributes(
      success?: true, pii_from_doc: include(first_name: 'FAKEY', last_name: 'MCFAKERSON'),
    )
    user = capture_session(uuid).user
    expect(user).to have_attributes(
      email_addresses: [], encrypted_password_digest: '', accepted_terms_at: nil,
    )
    expect(user.events.map(&:event_type)).to eq(['account_created'])
    expect(controller.current_user).to eq(user)
  end

  it 'makes an account from a passport chip' do
    uuid = start_digital_id_session

    expect(send_passport_chip_read(uuid)).to eq('verified' => true, 'account' => 'new')
    expect(capture_session(uuid).load_result.success?).to eq(true)
    expect(controller.current_user).to eq(capture_session(uuid).user)
  end

  it 'makes no account when the ID is refused' do
    allow(IdentityConfig.store).to receive(:digital_id_trusted_issuers).and_return({})

    expect { expect(present_wallet_mdl(start_digital_id_session)['verified']).to eq(false) }
      .not_to change(User, :count)
  end

  it 'never opens an account that exists, even for the same ID' do
    first = start_digital_id_session
    present_wallet_mdl(first)
    switch_phones
    second = start_digital_id_session

    expect(present_wallet_mdl(second)).to eq('verified' => true, 'account' => 'new')
    expect(capture_session(second).user).not_to eq(capture_session(first).user)
  end

  it 'makes one account, however many IDs the check takes' do
    uuid = start_digital_id_session
    present_wallet_mdl(uuid)

    expect { expect(send_passport_chip_read(uuid)).to eq('verified' => true) }
      .not_to change { [User.count, capture_session(uuid).user] }
  end

  it 'needs a second factor before the account page opens, and the website can add it' do
    present_wallet_mdl(start_digital_id_session)

    get '/account'
    expect(response).to redirect_to(authentication_methods_setup_url)
    get '/webauthn_setup', params: { platform: true }
    expect(response).to have_http_status(:ok)
    expect(Nokogiri::HTML(response.body).at_css('#user_email')['value']).to eq(APP_NAME)
  end

  context 'when the app adds a passkey' do
    let(:settings) { { passport_chip_passkey_enabled: true } }

    it 'lets the person delete the account, which has no password to ask for' do
      uuid = start_digital_id_session
      send_passport_chip_read(uuid)
      add_passkey(uuid)
      user = capture_session(uuid).user

      get '/account/delete'
      form = Nokogiri::HTML(response.body).at_css('form[action="/account/delete"]')
      expect(form.css('input[type=password]')).to be_empty
      post '/account/delete',
           params: { authenticity_token: form.at_css('[name=authenticity_token]')['value'] }

      expect(response).to redirect_to(root_url)
      expect(User.exists?(user.id)).to eq(false)
    end
  end

  it 'lets only the client that started a check go on with it' do
    uuid = start_digital_id_session
    switch_phones

    %w[/api/verify/digital_id /api/verify/passport_chip].each do |path|
      get path, params: { 'document-capture-session' => uuid }

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body).to eq('error' => 'claimed')
    end
  end

  it 'does not look at an ID until the person agrees' do
    expect { post_attested('/api/app/digital_id_sessions', { consent_given: false }) }
      .not_to change(DocumentCaptureSession, :count)

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to eq('error' => 'consent_required')
  end

  it 'refuses a request that the app on a real phone did not sign' do
    expect do
      post '/api/app/digital_id_sessions', params: { consent_given: true }, as: :json
    end.not_to change(DocumentCaptureSession, :count)

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body).to eq('error' => 'attestation')
  end

  context 'after too many tries' do
    let(:settings) { { doc_auth_max_attempts: 2, digital_id_trusted_issuers: {} } }

    it 'stops the phone, however many checks it starts' do
      first = start_digital_id_session
      expect(present_wallet_mdl(first)['verified']).to eq(false)
      second = start_digital_id_session
      expect(present_wallet_mdl(second)['verified']).to eq(false)

      get '/api/verify/digital_id', params: { 'document-capture-session' => second }
      expect(response).to have_http_status(:too_many_requests)
      post_attested('/api/app/digital_id_sessions', { consent_given: true })
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body).to eq('error' => 'rate_limited')

      switch_phones
      start_digital_id_session
    end
  end

  context 'when the server asks for the photo on the chip' do
    let(:settings) { { passport_chip_portrait_requested: true } }

    it 'does not send the app to a step that is in the browser' do
      expect(send_passport_chip_read(start_digital_id_session)).not_to have_key('next')
    end
  end

  context 'when the server says whose account a check is for' do
    let(:settings) { { passport_chip_account_hint_enabled: true } }

    it 'has nobody to name' do
      uuid = start_digital_id_session

      %w[/api/verify/digital_id /api/verify/passport_chip].each do |path|
        get path, params: { 'document-capture-session' => uuid }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).not_to have_key('account')
      end
    end
  end

  context 'when the server takes passkeys from the app' do
    let(:settings) { { passport_chip_passkey_enabled: true } }

    it 'has no account to add one to until the ID is verified' do
      uuid = start_digital_id_session
      get '/api/verify/passport_chip', params: { 'document-capture-session' => uuid }

      get '/api/verify/passport_chip/passkey', params: { 'document-capture-session' => uuid }

      expect(response).to have_http_status(:not_found)
    end

    it 'adds the first one at once, which opens the account' do
      uuid = start_digital_id_session
      send_passport_chip_read(uuid)

      expect(add_passkey(uuid)).to eq('verified' => true)
      user = capture_session(uuid).user
      expect(user.webauthn_configurations).to contain_exactly(
        have_attributes(
          name: 'This phone',
          platform_authenticator: true,
          transports: %w[internal hybrid],
        ),
      )
      expect(user.events.map(&:event_type)).to contain_exactly(
        'account_created', 'webauthn_platform_added'
      )
      expect(user.fully_registered?).to eq(true)
      get '/account'
      expect(response).to have_http_status(:ok)
    end

    it 'adds one after a wallet ID too, because the app first asks what it can send' do
      uuid = start_digital_id_session
      get '/api/verify/passport_chip', params: { 'document-capture-session' => uuid }
      present_wallet_mdl(uuid)

      expect(add_passkey(uuid)).to eq('verified' => true)
      expect(capture_session(uuid).user.webauthn_configurations.count).to eq(1)
    end

    it 'leaves the account it was signed in to when another check makes a new one' do
      first = start_digital_id_session
      send_passport_chip_read(first)
      add_passkey(first)
      second = start_digital_id_session
      present_wallet_mdl(second)

      expect(controller.current_user).to eq(capture_session(second).user)
      expect(controller.current_user).not_to eq(capture_session(first).user)
      expect(controller.user_session).not_to have_key(:auth_events)
    end
  end
end
