require 'webauthn/fake_client'
require_relative 'passport_chip_helper'

# Acts as an attested copy of the native app on one Android phone, opened with no website behind it.
# Every request it posts carries a real key attestation from certificates made for the test.
module NativeAppDigitalIdSessionHelper
  include AppAttestationHelper
  include DigitalIdHelper
  include PassportChipHelper

  PACKAGE_NAME = 'gov.example'.freeze
  SIGNING_FINGERPRINT = (['AB:CD:EF:01:23:45:67:89'] * 4).join(':').freeze
  MDL = 'org.iso.18013.5.1.mDL'.freeze
  MDL_ELEMENTS = {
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
  }.freeze

  def turn_on_digital_id_sessions(**settings)
    reader_key = OpenSSL::PKey::EC.generate('prime256v1')
    reader_certificate = digital_id_certificate(subject: '/C=US/CN=Spec Reader', key: reader_key)
    allow(IdentityConfig.store).to receive_messages(
      native_app_digital_id_sessions_enabled: true,
      native_app_attestation_enabled: true,
      native_app_attestation_android_root_certificates: [attestation_root.last.to_pem],
      native_app_android_apps: [
        { 'package_name' => PACKAGE_NAME, 'sha256_cert_fingerprints' => [SIGNING_FINGERPRINT] },
      ],
      digital_id_in_app_enabled: true,
      digital_id_trusted_issuers: digital_id_trusted_issuers(MDL),
      digital_id_openid4vp_certificate: reader_certificate.to_pem,
      digital_id_openid4vp_private_key: reader_key.to_pem,
      passport_chip_in_app_enabled: true,
      passport_chip_csca_certificates: [passport_country.last.to_pem],
      **settings,
    )
    allow(DocAuth::Dos::Requests::MrzRequest).to receive(:new).and_return(
      instance_double(
        DocAuth::Dos::Requests::MrzRequest,
        fetch: DocAuth::Response.new(success: true, extra: { vendor_name: 'DoS' }),
      ),
    )
  end

  # As it is outside of tests, so that a post that needs a CSRF token and has none is refused.
  def with_csrf_protection
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  def phone_key
    @phone_key ||= OpenSSL::PKey::EC.generate('prime256v1')
  end

  # Another phone has another key, and none of this one's cookies.
  def switch_phones
    @phone_key = nil
    reset!
  end

  def post_attested(path, params, challenge: nil)
    if challenge.nil?
      get '/api/internal/app_attestation/challenge'
      challenge = response.parsed_body['challenge']
    end
    body = params.to_json
    post path,
         params: body,
         headers: {
           'CONTENT_TYPE' => 'application/json',
           'X-Login-App' => '1',
           'X-Login-App-Attestation' => attestation_header('POST', path, body, challenge),
         }
    response.parsed_body
  end

  def attestation_header(method, path, body, challenge)
    client_data = {
      challenge:,
      method:,
      path:,
      body_sha256: OpenSSL::Digest::SHA256.hexdigest(body),
      iat: Time.zone.now.to_i,
    }.to_json
    payload = {
      platform: 'android',
      key_id: android_key_id(phone_key),
      client_data: Base64.urlsafe_encode64(client_data, padding: false),
      assertion: android_assertion(key: phone_key, client_data:),
      attestation: android_attestation(
        key: phone_key,
        package_name: PACKAGE_NAME,
        signing_digest: SIGNING_FINGERPRINT.delete(':').downcase,
        client_data:,
      ),
    }
    "v1.#{Base64.urlsafe_encode64(payload.to_json, padding: false)}"
  end

  # @return [String] the capture session's reference
  def start_digital_id_session
    post_attested('/api/app/digital_id_sessions', { consent_given: true })
    expect(response).to have_http_status(:created), -> { response.body }
    response.parsed_body['document_capture_session_uuid']
  end

  def present_wallet_mdl(uuid, **changes)
    elements = MDL_ELEMENTS.transform_values { |values| values.merge(changes.stringify_keys) }
    get '/api/verify/digital_id', params: { 'document-capture-session' => uuid }
    expect(response).to have_http_status(:ok), -> { response.body }
    nonce = response.parsed_body['nonce']
    stored = session[Idv::DigitalIdPresentationsController::REQUEST_SESSION_KEY]
    signing_digest = [SIGNING_FINGERPRINT.delete(':')].pack('H*')
    answer = digital_id_openid4vp_response(
      request: DigitalId::Request.from_session(stored),
      origin: "android:apk-key-hash:#{Base64.strict_encode64(signing_digest).delete('=')}",
      doc_type: MDL,
      elements:,
    )
    post_attested(
      '/api/verify/digital_id',
      {
        document_capture_session_uuid: uuid,
        nonce:,
        digital_id: { format: 'openid4vp_dc_api', response: JSON.generate(answer) },
      },
      challenge: nonce,
    )
  end

  def send_passport_chip_read(uuid)
    get '/api/verify/passport_chip', params: { 'document-capture-session' => uuid }
    expect(response).to have_http_status(:ok), -> { response.body }
    nonce = response.parsed_body['nonce']
    data_groups = passport_chip_data_groups.to_h do |number, contents|
      [number.to_s, Base64.strict_encode64(contents)]
    end
    post_attested(
      '/api/verify/passport_chip',
      {
        document_capture_session_uuid: uuid,
        nonce:,
        sod: Base64.strict_encode64(passport_chip_security_object),
        data_groups:,
        device: { access: 'PACE', clone_checks: [{ method: 'Chip Authentication', ok: true }] },
      },
      challenge: nonce,
    )
  end

  def add_passkey(uuid)
    get '/api/verify/passport_chip/passkey', params: { 'document-capture-session' => uuid }
    expect(response).to have_http_status(:ok), -> { response.body }
    nonce, public_key = response.parsed_body.values_at('nonce', 'public_key')
    credential = WebAuthn::FakeClient.new(request.base_url).create(
      challenge: public_key['challenge'], user_verified: true,
    )
    post_attested(
      '/api/verify/passport_chip/passkey',
      {
        document_capture_session_uuid: uuid,
        nonce:,
        attestation_object: credential.dig('response', 'attestationObject'),
        client_data_json: credential.dig('response', 'clientDataJSON'),
        transports: 'internal,hybrid',
        device_name: 'This phone',
      },
      challenge: nonce,
    )
  end

  # @return [Array(OpenSSL::PKey, OpenSSL::X509::Certificate)]
  def passport_country
    @passport_country ||= begin
      key = OpenSSL::PKey::EC.generate('prime256v1')
      [key, passport_certificate(subject: '/C=UT/CN=Utopia CSCA', key:)]
    end
  end

  def passport_chip_data_groups
    {
      1 => passport_data_group_1,
      2 => "\x75\x82\x10\x00\x7F\x61\x82\x0F\xFB\x02\x01\x01FAC\x00010\x00".b +
        "\xFF\xD8\xFF\xE0chip photo".b,
      14 => passport_data_group_14_with_chip_authentication,
    }
  end

  def passport_chip_security_object
    country_key, country_certificate = passport_country
    signer_key = OpenSSL::PKey::EC.generate('prime256v1')
    passport_security_object(
      data_groups: passport_chip_data_groups,
      signer_key:,
      signer_certificate: passport_certificate(
        subject: '/C=UT/CN=Utopia Document Signer',
        key: signer_key,
        issuer_key: country_key,
        issuer: country_certificate,
      ),
    )
  end
end
