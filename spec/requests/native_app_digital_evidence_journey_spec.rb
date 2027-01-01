require 'rails_helper'

# A signed-in native app verifies an identity with no document photos: the
# document step is an ID from the phone's wallet, or a passport chip read, that
# the server verified itself. A wallet mDL needs no selfie (the digital evidence
# pathway, NIST SP 800-63A-4 section 4.2.6.2); a chip read needs a selfie
# compared with the chip's photo first (the biometric pathway, 4.2.6.3). The
# app then sends the Social Security number to the digital evidence endpoints,
# starts the resolution check, and finishes the phone and password steps from
# their page descriptions.
RSpec.describe 'native app digital evidence journey' do
  include NativeAppClientHelper
  include DigitalIdHelper
  include PassportChipHelper

  let(:password) { 'salty pickles are great 123' }
  let(:user) { create(:user, :fully_registered, :with_authentication_app, password:) }
  let(:digital_evidence_enabled) { true }
  let(:digital_evidence_pathway) { false }
  let(:ssn) { '900-66-1234' }
  let(:fingerprint) { (['AB:CD:EF:01:23:45:67:89'] * 4).join(':') }
  let(:android_origin) do
    digest = [fingerprint.delete(':')].pack('H*')
    "android:apk-key-hash:#{Base64.strict_encode64(digest).delete('=')}"
  end
  let(:reader_key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:reader_certificate) do
    digital_id_certificate(subject: '/C=US/CN=Spec Reader', key: reader_key)
  end
  let(:mdl_elements) do
    {
      'org.iso.18013.5.1' => {
        'family_name' => 'MCFAKERSON',
        'given_name' => 'FAKEY',
        'birth_date' => CBOR::Tagged.new(1004, '1938-10-06'),
        'document_number' => 'D1234567',
        'issuing_country' => 'US',
        'issuing_jurisdiction' => 'US-MT',
        'expiry_date' => CBOR::Tagged.new(1004, '2099-12-31'),
        'resident_address' => '1 FAKE RD',
        'resident_city' => 'GREAT FALLS',
        'resident_state' => 'MT',
        'resident_postal_code' => '59010',
      },
    }
  end
  let(:country_key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:country_certificate) do
    passport_certificate(subject: '/C=UT/CN=Utopia CSCA', key: country_key)
  end
  let(:signer_key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:signer_certificate) do
    passport_certificate(
      subject: '/C=UT/CN=Utopia Document Signer',
      key: signer_key,
      issuer_key: country_key,
      issuer: country_certificate,
    )
  end
  let(:chip_photo) { "\xFF\xD8\xFF\xE0chip photo".b }
  let(:chip_data_groups) do
    {
      1 => passport_data_group_1,
      2 => "\x75\x82\x10\x00\x7F\x61\x82\x0F\xFB\x02\x01\x01FAC\x00010\x00".b + chip_photo,
      14 => passport_data_group_14_with_chip_authentication,
    }
  end
  let(:face_match) do
    instance_double(
      FaceMatch::Adapters::SelfHosted,
      capture_kind: nil,
      begin_capture: nil,
      compare: FaceMatch::Result.new(match: true, live: true, score: 0.99, vendor: 'spec'),
    )
  end
  let(:sod) do
    passport_security_object(data_groups: chip_data_groups, signer_key:, signer_certificate:)
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      idv_digital_evidence_enabled: digital_evidence_enabled,
      digital_id_satisfies_facial_match: digital_evidence_pathway,
      passport_chip_portrait_requested: true,
      native_app_page_json_enabled: true,
      native_app_document_step_enabled: true,
      native_app_attestation_enabled: true,
      digital_id_in_app_enabled: true,
      digital_id_trusted_issuers: digital_id_trusted_issuers('org.iso.18013.5.1.mDL'),
      digital_id_openid4vp_certificate: reader_certificate.to_pem,
      digital_id_openid4vp_private_key: reader_key.to_pem,
      native_app_android_apps: [
        { 'package_name' => 'gov.example', 'sha256_cert_fingerprints' => [fingerprint] },
      ],
      passport_chip_in_app_enabled: true,
      passport_chip_csca_certificates: [country_certificate.to_pem],
      doc_auth_passports_enabled: true,
      doc_auth_passports_percent: 100,
    )
    allow_any_instance_of(Idv::DigitalIdPresentationsController).to receive(:app_attested?)
      .and_return(true)
    allow_any_instance_of(Idv::PassportChipReadsController).to receive(:app_attested?)
      .and_return(true)
    allow_any_instance_of(Idv::DigitalEvidenceController).to receive(:app_attested?)
      .and_return(true)
    allow(FaceMatch).to receive(:adapter).and_return(face_match)
    allow(DocAuth::Dos::Requests::MrzRequest).to receive(:new).and_return(
      instance_double(
        DocAuth::Dos::Requests::MrzRequest,
        fetch: DocAuth::Response.new(success: true, extra: { vendor_name: 'DoS' }),
      ),
    )
    stub_request(:get, IdentityConfig.store.dos_passport_composite_healthcheck_endpoint)
      .to_return_json({ status: 200, body: { status: 'UP' } })
    user.phone_configurations.destroy_all

    app_open('/')
    app_submit(
      app_form(containing: { type: 'password' }),
      { { type: 'email' } => user.email, { type: 'password' } => password },
    )
    code = ROTP::TOTP.new(
      user.auth_app_configurations.first.otp_secret_key,
      interval: IdentityConfig.store.totp_code_interval,
    ).now
    app_submit(app_form(containing: { mask: 'code' }), { { mask: 'code' } => code })
    app_open('/verify')
    app_submit(app_page['forms'].first)
    app_submit(app_form(containing: { type: 'checkbox' }), { { type: 'checkbox' } => true })
  end

  let(:capture) { app_page['capture'] }
  let(:uuid) { capture['session'] }

  def present_wallet_mdl
    get '/api/verify/digital_id', params: { 'document-capture-session' => uuid }
    expect(response).to have_http_status(:ok), -> { response.body }
    nonce = response.parsed_body['nonce']
    stored = session[Idv::DigitalIdPresentationsController::REQUEST_SESSION_KEY]
    wallet_request = DigitalId::Request.from_session(stored)
    answer = digital_id_openid4vp_response(
      request: wallet_request, origin: android_origin,
      doc_type: 'org.iso.18013.5.1.mDL', elements: mdl_elements
    )
    post '/api/verify/digital_id',
         params: {
           document_capture_session_uuid: uuid,
           nonce:,
           digital_id: { format: 'openid4vp_dc_api', response: JSON.generate(answer) },
         },
         as: :json
    expect(response.parsed_body).to eq('verified' => true)
  end

  def send_chip_read
    get '/api/verify/passport_chip', params: { 'document-capture-session' => uuid }
    expect(response).to have_http_status(:ok), -> { response.body }
    post '/api/verify/passport_chip',
         params: {
           document_capture_session_uuid: uuid,
           nonce: response.parsed_body['nonce'],
           sod: Base64.strict_encode64(sod),
           data_groups: chip_data_groups.to_h do |number, contents|
             [number.to_s, Base64.strict_encode64(contents)]
           end,
           device: { access: 'PACE', clone_checks: [{ method: 'Chip Authentication', ok: true }] },
         },
         as: :json
    expect(response.parsed_body).to include('verified' => true)
  end

  def api(method, path, params = {})
    send(
      method, path,
      params: params.merge(document_capture_session_uuid: uuid),
      headers: { 'X-CSRF-Token' => app_page_csrf }.compact,
      as: :json
    )
    response.parsed_body
  end

  def app_page_csrf
    @app_page_csrf ||= app_page['csrf_token']
  end

  # Starts the check and asks again until it is done, as the app does
  def resolve
    body = api(:post, '/verify/digital_evidence/verify')
    3.times do
      break if body['resolution'] != 'pending'
      body = api(:get, '/verify/digital_evidence')
    end
    body
  end

  def finish_phone_and_password
    app_open('/verify/phone')
    expect(app_page['screen']).to eq('idv_phone')
    app_submit(app_form(containing: { type: 'tel' }), { { type: 'tel' } => '+1 202-555-1212' })
    app_screens_until('idv_phone_code', limit: 3) { |page| app_open(page['path']) }
    app_submit(
      app_form(containing: { mask: 'code' }),
      { { mask: 'code' } => Telephony::Test::Message.messages.last.otp },
    )
    expect(app_page['screen']).to eq('idv_enter_password')
    app_submit(app_form(containing: { type: 'password' }), { { type: 'password' } => password })
    expect(app_page['screen']).to eq('idv_personal_key')
  end

  def screens_seen
    app_pages_seen.keys
  end

  context 'with an mDL from the phone wallet' do
    it 'goes from the wallet to a verified profile with no document capture or selfie' do
      app_page_csrf
      present_wallet_mdl

      body = api(:post, '/verify/digital_evidence/ssn', ssn:)
      expect(response).to have_http_status(:ok)
      expect(body).to include(
        'step' => 'verify_info', 'resolution' => 'ready', 'evidence' => 'mdl_wallet',
        'path' => '/verify/verify_info'
      )

      body = resolve
      expect(body).to include('step' => 'phone', 'path' => '/verify/phone'), -> { body.to_s }

      finish_phone_and_password

      profile = user.reload.pending_profile || user.active_profile
      expect(profile).to be_present
      expect(profile.proofing_components).to include(
        'digital_evidence' => 'mdl_wallet',
        'document_type_received' => Idp::Constants::DocumentTypes::MDL,
      )
      expect(profile.idv_level).to eq('legacy_unsupervised')
      expect(profile.proofing_components).not_to have_key('verification_pathway')
      expect(screens_seen).not_to include('/verify/document_capture', '/verify/link_sent')
      expect(screens_seen.grep(/selfie|document_capture/)).to be_empty

      app_submit(app_form(containing: { type: 'checkbox' }), { { type: 'checkbox' } => true })
      expect(user.reload.identity_verified?).to eq(true)
    end

    context 'with the digital evidence pathway accepted' do
      let(:digital_evidence_pathway) { true }

      it 'reaches IAL2 with no selfie and records the pathway (4.2.6.2)' do
        app_page_csrf
        present_wallet_mdl
        api(:post, '/verify/digital_evidence/ssn', ssn:)
        expect(resolve).to include('step' => 'phone')
        finish_phone_and_password

        profile = user.reload.pending_profile || user.active_profile
        expect(profile.proofing_components).to include(
          'digital_evidence' => 'mdl_wallet', 'verification_pathway' => 'digital_evidence',
        )
        expect(profile.idv_level).to eq('unsupervised_with_digital_id')
        expect(profile.facial_match?).to eq(true)
      end
    end

    it 'records the evidence type, and never the SSN, in analytics and the logs' do
      analytics = FakeAnalytics.new
      allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(analytics)
      log = StringIO.new
      logger = ActiveSupport::Logger.new(log)
      allow(Rails).to receive(:logger).and_return(logger)
      ActionController::Base.logger = logger
      app_page_csrf

      present_wallet_mdl
      api(:post, '/verify/digital_evidence/ssn', ssn:)
      resolve

      expect(analytics).to have_logged_event(
        :idv_digital_evidence_accepted, evidence: 'mdl_wallet'
      )
      expect(analytics).to have_logged_event(
        :idv_digital_evidence_step_answered,
        hash_including(action: 'ssn', step: 'verify_info'),
      )
      expect(analytics).to have_logged_event(
        'IdV: doc auth verify proofing results',
        hash_including(
          success: true,
          proofing_components: hash_including(digital_evidence: 'mdl_wallet'),
        ),
      )
      plain = ssn.delete('-')
      expect(analytics.events.to_json).not_to include(plain, ssn)
      expect(log.string).not_to include(plain)
      expect(log.string).not_to include(ssn)
    ensure
      ActionController::Base.logger = Rails.application.config.logger
    end

    it 'says when the SSN does not match the name and date of birth' do
      app_page_csrf
      present_wallet_mdl

      api(:post, '/verify/digital_evidence/ssn', ssn: '123-45-6789')
      body = resolve

      expect(response).to have_http_status(:unprocessable_content)
      expect(body).to include(
        'error' => 'resolution_failed', 'path' => '/verify/session/errors/warning',
      )
      expect(body['remaining_attempts']).to be_a(Integer)
      expect(user.reload.profiles).to be_empty
    end

    it 'refuses an SSN in the wrong form' do
      app_page_csrf
      present_wallet_mdl

      body = api(:post, '/verify/digital_evidence/ssn', ssn: '12-3')

      expect(response).to have_http_status(:unprocessable_content)
      expect(body).to include('error' => 'ssn_invalid')
    end

    it 'turns away a capture session that is not the one this person was given' do
      app_page_csrf
      present_wallet_mdl

      post '/verify/digital_evidence/ssn',
           params: { document_capture_session_uuid: SecureRandom.uuid, ssn: },
           as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  context 'with a passport chip read' do
    def take_selfie
      body = api(:get, '/verify/digital_evidence/selfie')
      expect(body).to include('step' => 'selfie', 'nonce' => a_kind_of(String))
      api(
        :post, '/verify/digital_evidence/selfie',
        nonce: body['nonce'], selfie: { image: Base64.strict_encode64('live face') }
      )
    end

    it 'is not taken without a selfie (4.2.6.3)' do
      app_page_csrf
      send_chip_read

      expect(api(:get, '/verify/digital_evidence')).to include('step' => 'selfie')
      body = api(:post, '/verify/digital_evidence/ssn', ssn:)
      expect(response).to have_http_status(:conflict)
      expect(body).to include('error' => 'selfie_required', 'step' => 'selfie')
    end

    it 'takes a selfie, asks for an address, then goes on to a verified profile' do
      app_page_csrf
      send_chip_read

      body = take_selfie
      expect(body).to include('step' => 'ssn', 'evidence' => 'passport_chip'), -> { body.to_s }
      expect(face_match).to have_received(:compare).with(
        reference: chip_photo, probe: 'live face', capture: nil,
      )

      body = api(:post, '/verify/digital_evidence/ssn', ssn:)
      expect(body).to include(
        'step' => 'address', 'evidence' => 'passport_chip', 'path' => '/verify/address',
      )

      body = api(:post, '/verify/digital_evidence/verify')
      expect(body).to include('step' => 'address')

      body = api(
        :post, '/verify/digital_evidence/address',
        address1: '1 Main St', city: 'Helena', state: 'MT', zipcode: '59601'
      )
      expect(body).to include('step' => 'verify_info')

      body = resolve
      expect(body).to include('step' => 'phone'), -> { body.to_s }

      finish_phone_and_password
      profile = user.reload.pending_profile || user.active_profile
      expect(profile.proofing_components).to include(
        'digital_evidence' => 'passport_chip',
        'verification_pathway' => 'biometric',
        'document_type_received' => Idp::Constants::DocumentTypes::PASSPORT,
      )
      expect(profile.idv_level).to eq('unsupervised_with_selfie')
      expect(screens_seen.grep(/document_capture/)).to be_empty
    end
  end

  context 'with the digital evidence path turned off' do
    let(:digital_evidence_enabled) { false }

    it 'is unavailable, and the document step waits as it always has' do
      app_page_csrf
      present_wallet_mdl

      body = api(:post, '/verify/digital_evidence/ssn', ssn:)
      expect(response).to have_http_status(:service_unavailable)
      expect(body).to eq('error' => 'unavailable')

      app_open(capture['next'])
      app_submit(app_page['forms'].first)
      expect(app_page['screen']).to eq('idv_ssn')
      app_submit(app_form(containing: { mask: 'ssn' }), { { mask: 'ssn' } => ssn })
      expect(app_page['screen']).to eq('idv_verify_info')
    end
  end

  context 'before any evidence is sent' do
    it 'says the evidence is missing' do
      app_page_csrf
      body = api(:post, '/verify/digital_evidence/ssn', ssn:)

      expect(response).to have_http_status(:conflict)
      expect(body).to include('error' => 'evidence_missing')
    end
  end
end
