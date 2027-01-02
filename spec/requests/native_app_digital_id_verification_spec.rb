require 'rails_helper'

# Someone whose account was just made from an ID they showed in the native app goes on to verify
# their identity: a Social Security number, a passkey, then the website's own steps.
RSpec.describe 'native app digital ID verification' do
  include NativeAppDigitalIdSessionHelper
  include NativeAppClientHelper

  let(:ssn) { '900-66-1234' }
  let(:settings) { {} }

  around { |example| with_csrf_protection(&example) }

  before do
    turn_on_digital_id_sessions(
      native_app_digital_id_verification_enabled: true,
      idv_digital_evidence_enabled: true,
      native_app_page_json_enabled: true,
      **settings,
    )
  end

  def send_ssn(uuid, ssn:)
    post_attested('/api/app/digital_id_sessions/ssn', { document_capture_session_uuid: uuid, ssn: })
  end

  # Adds a passkey on the website's page, from the description that the app draws it with
  def add_passkey_on_page(path)
    app_open(path)
    expect(app_page['screen']).to eq('webauthn_setup')
    options = app_page['webauthn']
    made = WebAuthn::FakeClient.new(request.base_url, encoding: :base64).create(
      challenge: Base64.strict_encode64(Base64.urlsafe_decode64(options['challenge'])),
      user_verified: true,
    )
    answer = {
      options['fields']['credential_id'] => made['rawId'],
      options['fields']['attestation_object'] => made.dig('response', 'attestationObject'),
      options['fields']['client_data_json'] => made.dig('response', 'clientDataJSON'),
      options['fields']['transports'] => 'internal,hybrid',
      options['fields']['authenticator_data_flags'] => '69',
    }
    form = app_page['forms'][options['form']]
    form['fields'].each { |field| field['value'] = answer.fetch(field['name'], field['value']) }
    app_submit(form)
  end

  def accept_rules_of_use
    expect(app_page['path']).to eq('/rules_of_use')
    app_submit(app_form(containing: { type: 'checkbox' }), { { type: 'checkbox' } => true })
  end

  def set_password(password)
    expect(app_page['path']).to eq('/manage/password')
    app_submit(
      app_form(action: '/manage/password'),
      { { name: 'update_user_password_form[password]' } => password,
        { name: 'update_user_password_form[password_confirmation]' } => password },
    )
    expect(app_page['screen']).to eq('idv_enter_password')
  end

  context 'with a wallet ID' do
    it 'checks the number, then asks for a passkey, then goes on to the phone step' do
      uuid = start_digital_id_session
      expect(present_wallet_mdl(uuid)).to eq(
        'verified' => true, 'account' => 'new', 'next' => 'ssn',
      )

      expect(send_ssn(uuid, ssn:)).to eq(
        'result' => 'needs_phone', 'next' => '/webauthn_setup?platform=true',
      )
      expect(response).to have_http_status(:ok)

      add_passkey_on_page(response.parsed_body['next'])
      accept_rules_of_use
      expect(app_page['screen']).to eq('idv_phone')
      app_submit(app_form(containing: { type: 'tel' }), { { type: 'tel' } => '+1 202-555-1212' })
      app_screens_until('idv_phone_code', limit: 3) { |page| app_open(page['path']) }
      app_submit(
        app_form(containing: { mask: 'code' }),
        { { mask: 'code' } => Telephony::Test::Message.messages.last.otp },
      )
      # The account has no password yet, and the last step encrypts what was verified with one
      set_password('salty old password')
      # Someone who forgets it has no email address to get a link at, so they set another one
      app_open(app_link(t('idv.forgot_password.link_text'))['href'])
      set_password('salty new password')
      app_submit(
        app_form(action: '/verify/enter_password'), { { type: 'password' } => 'salty new password' }
      )
      expect(app_page['screen']).to eq('idv_personal_key')
      verified = controller.current_user.active_profile.decrypt_pii('salty new password')
      expect(verified.first_name).to eq('FAKEY')
      expect(SsnFormatter.normalize(verified.ssn)).to eq(ssn.delete('-'))
    end

    context 'when the app added a passkey first' do
      let(:settings) { { passport_chip_passkey_enabled: true } }

      it 'goes straight on to the phone step' do
        uuid = start_digital_id_session
        get '/api/verify/passport_chip', params: { 'document-capture-session' => uuid }
        present_wallet_mdl(uuid)
        expect(add_passkey(uuid)).to eq('verified' => true)

        expect(send_ssn(uuid, ssn:)).to eq('result' => 'needs_phone', 'next' => '/verify/phone')
        app_open('/verify/phone')
        expect(app_page['screen']).to eq('idv_phone')
      end
    end

    it 'tells the vendor when the person agreed, which is before they showed the ID' do
      agreed_at = Time.zone.now
      uuid = travel_to(agreed_at) { start_digital_id_session }
      travel_to(agreed_at + 5.minutes) { present_wallet_mdl(uuid) }
      expect(Idv::Agent).to receive(:new)
        .with(hash_including(consent_given_at: agreed_at.iso8601)).and_call_original

      travel_to(agreed_at + 6.minutes) { send_ssn(uuid, ssn:) }
      expect(response.parsed_body['result']).to eq('needs_phone')
    end

    it 'says so when the number is not a Social Security number' do
      uuid = start_digital_id_session
      present_wallet_mdl(uuid)

      expect(send_ssn(uuid, ssn: '12-3')).to eq('result' => 'failed', 'error' => 'ssn_invalid')
      expect(response).to have_http_status(:unprocessable_content)
    end

    context 'when the number does not match' do
      let(:settings) { { idv_max_attempts: 2 } }

      it 'says so, and stops after too many tries' do
        uuid = start_digital_id_session
        present_wallet_mdl(uuid)

        expect(send_ssn(uuid, ssn: '123-45-6789')).to eq(
          'result' => 'failed', 'error' => 'ssn_no_match',
        )
        expect(response).to have_http_status(:unprocessable_content)
        # The last try that is allowed, then one with the right number
        ['123-45-6789', ssn].each do |number|
          expect(send_ssn(uuid, ssn: number)).to eq('error' => 'rate_limited')
          expect(response).to have_http_status(:too_many_requests)
        end
      end
    end

    it 'does not blame the number when the check could not be made' do
      uuid = start_digital_id_session
      # The mock vendor cannot be reached for anyone with this name
      present_wallet_mdl(uuid, given_name: 'FAIL')

      expect(send_ssn(uuid, ssn:)).to eq('error' => 'vendor_error')
      expect(response).to have_http_status(:bad_gateway)
    end

    it 'does not send the person on when the check did not finish' do
      allow(ResolutionProofingJob).to receive(:perform_now)
      uuid = start_digital_id_session
      present_wallet_mdl(uuid)

      expect(send_ssn(uuid, ssn:)).to eq('error' => 'vendor_error')
      expect(response).to have_http_status(:bad_gateway)
    end

    it 'never returns or logs the number' do
      analytics = FakeAnalytics.new
      allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(analytics)
      log = StringIO.new
      logger = ActiveSupport::Logger.new(log)
      allow(Rails).to receive(:logger).and_return(logger)
      ActionController::Base.logger = logger
      uuid = start_digital_id_session
      present_wallet_mdl(uuid)
      send_ssn(uuid, ssn:)

      expect(response.parsed_body['result']).to eq('needs_phone')
      [response.body, analytics.events.to_json, log.string].each do |written|
        expect(written).not_to include(ssn)
        expect(written).not_to include(ssn.delete('-'))
      end
    ensure
      ActionController::Base.logger = Rails.application.config.logger
    end
  end

  context 'with a passport chip' do
    let(:settings) { { passport_chip_portrait_requested: true } }
    let(:face_match) do
      instance_double(
        FaceMatch::Adapters::SelfHosted,
        capture_kind: nil,
        begin_capture: nil,
        compare: FaceMatch::Result.new(match: true, live: true, score: 0.99, vendor: 'spec'),
      )
    end

    before { allow(FaceMatch).to receive(:adapter).and_return(face_match) }

    it 'asks for a selfie, the number and a passkey, then for the address a passport lacks' do
      uuid = start_digital_id_session
      expect(send_passport_chip_read(uuid)).to eq(
        'verified' => true, 'account' => 'new', 'next' => 'selfie',
      )
      expect(send_ssn(uuid, ssn:)).to eq(
        'error' => 'selfie_required',
        'step' => 'selfie',
        'path' => '/verify/digital_evidence/selfie',
      )
      expect(response).to have_http_status(:conflict)

      get '/verify/digital_evidence/selfie', params: { document_capture_session_uuid: uuid }
      nonce = response.parsed_body['nonce']
      answer = post_attested(
        '/verify/digital_evidence/selfie',
        {
          document_capture_session_uuid: uuid,
          nonce:,
          selfie: { image: Base64.strict_encode64('live face') },
        },
        challenge: nonce,
      )
      expect(answer).to include('step' => 'ssn')

      expect(send_ssn(uuid, ssn:)).to eq(
        'result' => 'needs_phone', 'next' => '/webauthn_setup?platform=true',
      )
      add_passkey_on_page(response.parsed_body['next'])
      accept_rules_of_use
      expect(app_page['path']).to eq('/verify/address')
    end
  end

  it 'takes the number only from the client that made the account' do
    uuid = start_digital_id_session
    present_wallet_mdl(uuid)
    switch_phones

    expect(send_ssn(uuid, ssn:)).to eq('error' => 'claimed')
    expect(response).to have_http_status(:conflict)
  end

  it 'refuses a number that the app on a real phone did not send' do
    uuid = start_digital_id_session
    present_wallet_mdl(uuid)
    post '/api/app/digital_id_sessions/ssn',
         params: { document_capture_session_uuid: uuid, ssn: }, as: :json

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body).to eq('error' => 'attestation')
  end

  it 'asks for nothing more when the ID cannot verify the person' do
    allow(Idv::DigitalEvidence).to receive(:pathway_for).and_return([nil, 'issuer_not_accepted'])

    expect(present_wallet_mdl(start_digital_id_session)).to eq(
      'verified' => true, 'account' => 'new',
    )
  end

  [
    { native_app_digital_id_verification_enabled: false },
    { idv_digital_evidence_enabled: false },
    { idv_sp_required: true },
  ].each do |setting|
    context "with #{setting}" do
      let(:settings) { setting }

      it 'makes the account and does not offer to verify it' do
        uuid = start_digital_id_session
        expect(present_wallet_mdl(uuid)).to eq('verified' => true, 'account' => 'new')

        send_ssn(uuid, ssn:)
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
