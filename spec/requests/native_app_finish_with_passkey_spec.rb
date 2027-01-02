require 'rails_helper'

# Someone whose account was made from an ID they showed in the native app has a passkey and no
# password. They finish verifying with the passkey, and it alone opens what was verified after that.
RSpec.describe 'native app finishing an ID check with a passkey' do
  include NativeAppDigitalIdSessionHelper
  include NativeAppClientHelper
  include OidcAuthHelper

  let(:password) { 'salty new password' }

  around { |example| with_csrf_protection(&example) }

  before do
    turn_on_digital_id_sessions(
      native_app_digital_id_verification_enabled: true,
      native_app_page_json_enabled: true,
      native_app_passkey_sign_in_enabled: true,
      idv_digital_evidence_enabled: true,
      feature_passkey_unlock_enabled: true,
    )
    go_to_last_step
  end

  after { expect(app_pages_seen.compact).to be_empty }

  # An ID, a Social Security number, a passkey and a phone number
  def go_to_last_step
    uuid = start_digital_id_session
    present_wallet_mdl(uuid)
    post_attested(
      '/api/app/digital_id_sessions/ssn',
      { document_capture_session_uuid: uuid, ssn: '900-66-1234' },
    )
    app_open(response.parsed_body['next'])
    answer_passkey_prompt
    expect(app_page['path']).to eq('/rules_of_use')
    app_submit(app_form(containing: { type: 'checkbox' }), { { type: 'checkbox' } => true })
    app_submit(app_form(containing: { type: 'tel' }), { { type: 'tel' } => '+1 202-555-1212' })
    app_screens_until('idv_phone_code', limit: 3) { |page| app_open(page['path']) }
    app_submit(
      app_form(containing: { mask: 'code' }),
      { { mask: 'code' } => Telephony::Test::Message.messages.last.otp },
    )
    expect(app_page['screen']).to eq('idv_enter_password')
  end

  # The phone's own passkeys, which support the PRF extension
  def phone
    @phone ||= WebAuthn::FakeClient.new(request.base_url, encoding: :base64)
  end

  def prf_output(salt)
    @prf_secret ||= SecureRandom.random_bytes(32)
    Base64.strict_encode64(
      OpenSSL::HMAC.digest('SHA256', @prf_secret, Base64.urlsafe_decode64(salt)),
    )
  end

  # @param [String] kind create or get
  # @param [Hash] asked The options that a page or the sign-in gives the app
  def use_passkey(kind, asked)
    made = phone.public_send(
      kind,
      challenge: Base64.strict_encode64(Base64.urlsafe_decode64(asked['challenge'])),
      user_verified: asked['user_verification'] == 'required',
    )
    {
      credential_id: made['rawId'],
      client_data_json: made.dig('response', 'clientDataJSON'),
      attestation_object: made.dig('response', 'attestationObject'),
      authenticator_data: made.dig('response', 'authenticatorData'),
      signature: made.dig('response', 'signature'),
      prf_output: prf_output(asked['prf_salt']),
    }
  end

  # What the app does with the passkey prompt on any page
  def answer_passkey_prompt
    asked = app_page['webauthn']
    answer = {
      **use_passkey(asked['kind'], asked),
      transports: 'internal,hybrid',
      authenticator_data_flags: '69',
    }
    form = app_page['forms'][asked['form']]
    asked['fields'].each do |name, field_name|
      form['fields'].find { |field| field['name'] == field_name }['value'] = answer[name.to_sym]
    end
    app_submit(form)
  end

  # With nothing left of the visit before but the phone and its passkey
  # @param [Boolean] prf Whether this version of the app knows to ask the passkey for a PRF result
  def come_back_with_passkey(prf: true)
    get '/api/app/passkey_sign_in'
    nonce, asked = response.parsed_body.values_at('nonce', 'public_key')
    answer = use_passkey('get', asked)
    answer.delete(:prf_output) if !prf
    post_attested('/api/app/passkey_sign_in', { nonce:, **answer.compact }, challenge: nonce)
    expect(response.parsed_body['signed_in']).to eq(true)
    response.parsed_body['next']
  end

  def create_password
    expect(app_page['path']).to eq('/manage/password')
    app_submit(
      app_form(action: '/manage/password'),
      { { name: 'update_user_password_form[password]' } => password,
        { name: 'update_user_password_form[password_confirmation]' } => password },
    )
  end

  def user
    User.sole
  end

  # What this session can read of what was verified
  def opened
    user_session = controller.user_session.with_indifferent_access
    Pii::Cacher.new(user, user_session).fetch(user.active_profile.id)
  end

  it 'finishes, and the next sign-in with the passkey opens what was verified' do
    expect(app_body_text).to include(t('passkey_unlock.protect.info', app_name: APP_NAME))
    expect(app_page['step']['label']).to eq(t('step_indicator.flows.idv.secure_account'))
    answer_passkey_prompt
    expect(app_page['screen']).to eq('idv_personal_key')
    expect(app_page['step']['label']).to eq(t('step_indicator.flows.idv.secure_account'))
    expect(user.active_profile.encrypted_pii_multi_region).to be_nil

    reset!
    expect(come_back_with_passkey).to eq('/account')
    expect(opened.first_name).to eq('FAKEY')
    expect(SsnFormatter.normalize(opened.ssn)).to eq('900661234')
  end

  context 'with an agency that asks for what was verified' do
    let(:agency_request) { openid_connect_authorize_path(ial2_params) }

    before do
      answer_passkey_prompt
      # An agency is given an email address with every sign-in
      create(:email_address, user:)
      reset!
      get agency_request
    end

    it 'goes on to the agency without asking for anything else' do
      app_open(come_back_with_passkey)

      expect(app_page['screen']).to eq('completed')
      expect(response.body).to include('FAKEY')
    end

    it 'asks for the passkey once more when the sign-in did not open it' do
      expect(come_back_with_passkey(prf: false)).to eq('/login/password')
      expect(opened).to be_nil

      app_open('/login/password')
      expect(app_body_text).to include(t('passkey_unlock.open.info'))
      answer_passkey_prompt
      expect(app_page['screen']).to eq('completed')
      expect(response.body).to include('FAKEY')
    end
  end

  it 'lets the person create a password instead, and either one opens what was verified' do
    app_open(app_link(t('passkey_unlock.create_password'))['href'])
    create_password
    expect(app_page['screen']).to eq('idv_enter_password')
    expect(app_page['webauthn']).to be_nil
    app_submit(app_form(action: '/verify/enter_password'), { { type: 'password' } => password })
    expect(app_page['screen']).to eq('idv_personal_key')
    expect(user.active_profile.decrypt_pii(password).first_name).to eq('FAKEY')

    reset!
    come_back_with_passkey
    expect(opened.first_name).to eq('FAKEY')
  end

  it 'lets the person create a password later, and either one opens what was verified' do
    answer_passkey_prompt
    reset!
    come_back_with_passkey
    app_open('/manage/password')
    create_password
    expect(user.active_profile.decrypt_pii(password).first_name).to eq('FAKEY')

    reset!
    come_back_with_passkey
    expect(opened.first_name).to eq('FAKEY')
  end
end
