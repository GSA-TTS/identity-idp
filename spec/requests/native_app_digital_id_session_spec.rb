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

  it 'checks a wallet ID with no account' do
    uuid = start_digital_id_session

    expect(response.parsed_body['expires_in']).to eq(900)
    expect(capture_session(uuid).user).to be_nil
    expect(present_wallet_mdl(uuid)).to eq('verified' => true)
    expect(capture_session(uuid).load_result).to have_attributes(
      success?: true, pii_from_doc: include(first_name: 'FAKEY', last_name: 'MCFAKERSON'),
    )
  end

  it 'reads a passport chip with no account' do
    uuid = start_digital_id_session

    expect(send_passport_chip_read(uuid)).to eq('verified' => true)
    expect(capture_session(uuid).load_result.success?).to eq(true)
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

  it 'refuses a request that the app on a real phone did not sign' do
    expect do
      post '/api/app/digital_id_sessions', params: {}, as: :json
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
      post_attested('/api/app/digital_id_sessions', {})
      expect(response).to have_http_status(:too_many_requests)
      expect(response.parsed_body).to eq('error' => 'rate_limited')

      switch_phones
      start_digital_id_session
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

    it 'has no account to add one to' do
      uuid = start_digital_id_session
      send_passport_chip_read(uuid)

      get '/api/verify/passport_chip/passkey', params: { 'document-capture-session' => uuid }

      expect(response).to have_http_status(:not_found)
    end
  end
end
