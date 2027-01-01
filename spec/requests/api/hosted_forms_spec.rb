require 'rails_helper'

# An agency publishes a form, a person fills it in on their phone, and the agency opens it. Both
# ends of each envelope are played here with keys that the IdP is never given.
RSpec.describe 'hosted forms API' do
  let(:password) { RequestHelper::VALID_PASSWORD }
  let(:user) { create(:user, :proofed, password:) }
  let(:issuer) { 'urn:gov:example:forms' }
  let!(:service_provider) do
    create(
      :service_provider, :active, :idv,
      issuer:, certs: ['saml_test_sp'], pkce: nil,
      agency: create(:agency, name: 'Sample Agency')
    )
  end
  let(:enabled) { true }
  let(:allowed_issuers) { [issuer] }
  let(:agency_key) { { seal: new_sealing_key, sign: new_sealing_key } }
  let(:spare_key) { { seal: new_sealing_key, sign: new_sealing_key } }
  let(:phone_signer) { new_sealing_key }
  let(:phone_opener) { new_sealing_key }
  let(:form_id) { SecureRandom.uuid }
  let(:fields) do
    [
      { name: 'name', type: 'fact', fact: 'FullName' },
      { name: 'ssn', type: 'fact', fact: 'SocialSecurityNumber' },
      { name: 'worked', type: 'yesno', ask: 'Did you work this week?' },
    ]
  end
  let(:definition) do
    { '$schema': HostedFormPublishForm::SCHEMA, name: 'Weekly claim', fields: }.to_json
  end
  let(:version) do
    {
      number: 1,
      definition:,
      acr_values: Saml::Idp::Constants::IAL_VERIFIED_ACR,
      prefill: %w[given_name family_name social_security_number],
      retention_days: 30,
      sign_in_again: false,
    }
  end
  let(:analytics) { FakeAnalytics.new }
  let(:root) { 'http://www.example.com/' }

  before do
    allow(IdentityConfig.store).to receive_messages(
      hosted_forms_enabled: enabled,
      hosted_forms_allowed_issuers: allowed_issuers,
      feature_client_credentials_enabled: true,
      client_credentials_clients: [
        { 'issuer' => issuer, 'scopes' => ['forms'], 'audiences' => ["#{root}api/agency"] },
      ],
    )
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(analytics)
  end

  def json
    JSON.parse(response.body, symbolize_names: true)
  end

  def kid(key)
    SealedEnvelope.thumbprint(public_jwk_for(key[:seal]))
  end

  def public_halves(key)
    key.transform_values { |half| public_jwk_for(half) }
  end

  def portal(method, path, body = {})
    public_send(
      method, path,
      params: method == :get ? { issuer:, **body } : { issuer:, **body }.to_json,
      headers: {
        'Content-Type' => 'application/json',
        'X-LOGIN-DASHBOARD-TOKEN' => IdentityConfig.store.dashboard_api_token,
      }
    )
  end

  def machine_token(client_id: issuer, audience: "#{root}api/agency", scopes: ['forms'])
    ClientCredentials::AccessTokenIssuer.issue(client_id:, audience:, scopes:).token
  end

  def machine(method, path, body = {}, token: machine_token)
    public_send(
      method, path,
      params: method == :get ? body : body.to_json,
      headers: { 'Content-Type' => 'application/json', 'Authorization' => "Bearer #{token}" }
    )
  end

  def person(method, path, body = {})
    public_send(
      method, path,
      params: body.to_json, headers: { 'Content-Type' => 'application/json' }
    )
  end

  def set_keys(current: agency_key, spare: spare_key)
    portal(
      :put, '/api/agency/form_keys',
      current: public_halves(current), spare: spare && public_halves(spare)
    )
    expect(response).to have_http_status(:ok), response.body
  end

  def publish(retired: false, **changes)
    portal(:put, "/api/agency/forms/#{form_id}", retired:, version: version.merge(changes))
    expect(response).to have_http_status(:ok), response.body
  end

  def set_up_form(**changes)
    set_keys
    publish(**changes)
  end

  def start(version: 1, consent: self.version[:prefill])
    person(:post, "/api/forms/#{form_id}/submissions", { version:, consent: })
  end

  def started_submission
    start
    expect(response).to have_http_status(:created), response.body
    json
  end

  def device
    SealedEnvelope.thumbprint(public_jwk_for(phone_signer))
  end

  def answers_context(started)
    ['login-notify/reply/1', issuer, started[:subject],
     "form/#{form_id}/#{started[:form][:version]}/#{started[:id]}", device].join("\n")
  end

  def message_context(started, message_id, to:)
    about = "form/#{started[:id]}/#{message_id}"
    if to == :person
      ['login-notify/1', issuer, started[:subject], 'status', about, device].join("\n")
    else
      ['login-notify/reply/1', issuer, started[:subject], about, device].join("\n")
    end
  end

  def seal_answers(started, body: { record: { worked: true } }, signer: phone_signer)
    started[:keys].to_h do |key|
      [key[:kid], SealedEnvelope.seal(
        body,
        recipient: key[:seal], signing_key: signer, context: answers_context(started),
      )]
    end
  end

  def send_answers(started, envelopes: seal_answers(started), signer: phone_signer)
    person(
      :put, "/api/form_submissions/#{started[:id]}",
      { device: public_jwk_for(signer), envelopes: }
    )
  end

  def sent_submission
    started = started_submission
    send_answers(started)
    expect(response).to have_http_status(:ok), response.body
    started
  end

  def seal_copies(started, message_id, body)
    [agency_key, spare_key].to_h do |key|
      [kid(key), SealedEnvelope.seal(
        body,
        recipient: public_jwk_for(key[:seal]), signing_key: agency_key[:sign],
        context: message_context(started, message_id, to: :person)
      )]
    end
  end

  def seal_message(started, message_id, body, to:)
    if to == :person
      SealedEnvelope.seal(
        body,
        recipient: public_jwk_for(phone_opener), signing_key: agency_key[:sign],
        context: message_context(started, message_id, to:)
      )
    else
      SealedEnvelope.seal(
        body,
        recipient: public_jwk_for(agency_key[:seal]), signing_key: phone_signer,
        context: message_context(started, message_id, to:)
      )
    end
  end

  it 'carries a form from an agency to a person and back without being able to read it' do
    set_up_form

    get "/api/forms/#{form_id}"
    expect(json).to include(
      id: form_id,
      version: 1,
      definition:,
      digest: Digest::SHA256.urlsafe_base64digest(definition),
      agency: 'Sample Agency',
      prefill: %w[given_name family_name social_security_number],
      max_bytes: 2_000_000,
    )

    sign_in_user(user)
    started = started_submission
    expect(started).to include(
      issuer:,
      subject: AgencyIdentity.find_by(user:, agency: service_provider.agency).uuid,
      form: { id: form_id, version: 1, digest: Digest::SHA256.urlsafe_base64digest(definition) },
      # The Social Security number goes to the agency, and not to the phone.
      prefill: { given_name: 'FAKEY', family_name: 'MCFAKERSON' },
    )
    expect(started[:keys]).to eq(
      [
        { kid: kid(agency_key), role: 'current', **public_halves(agency_key) },
        { kid: kid(spare_key), role: 'spare', **public_halves(spare_key) },
      ],
    )

    answers = {
      'record' => { 'name' => 'Fakey Mcfakerson', 'worked' => true },
      'back' => public_jwk_for(phone_opener).stringify_keys,
    }
    send_answers(started, envelopes: seal_answers(started, body: answers))
    expect(response).to have_http_status(:ok)
    receipt = json
    expect(receipt).to include(
      status: 'submitted', agency: 'Sample Agency', form: include(name: 'Weekly claim'),
    )

    # The agency's own system sees that something came, and when.
    machine(:get, '/api/agency/form_submissions', { status: 'submitted' })
    expect(json[:submissions].sole).to include(
      id: started[:id], status: 'submitted', sealed_to: [kid(agency_key), kid(spare_key)],
      messages_waiting: 0
    )
    expect(json[:submissions].sole.keys).to_not include(:subject, :envelopes, :statement)

    machine(:get, "/api/agency/form_submissions/#{started[:id]}")
    parcel = JSON.parse(response.body)
    expect(parcel['statement']).to eq(receipt[:statement])
    expect(parcel['keys']).to eq(started[:keys].map(&:deep_stringify_keys))

    # It checks Login.gov's word against the published keys before it opens anything.
    get '/api/openid_connect/certs'
    jwks = JWT::JWK::Set.new(JSON.parse(response.body))
    statement, header = JWT.decode(
      parcel['statement'], nil, true,
      algorithms: ['RS256'], jwks:, iss: root, verify_iss: true, aud: issuer, verify_aud: true
    )
    expect(header['typ']).to eq('form-statement+jwt')
    expect(statement).to include(
      'sub' => started[:subject],
      'acr' => Saml::Idp::Constants::IAL_VERIFIED_ACR,
      'verified_at' => user.active_profile.verified_at.to_i,
      'submission' => started[:id],
      'form' => started[:form].stringify_keys,
      'device' => device,
      'shared' => %w[given_name family_name social_security_number],
    )
    expect(statement['iat']).to be_within(5).of(Time.zone.now.to_i)
    expect(statement['jti']).to be_present

    # Either key opens the answers, and each envelope is the one Login.gov signed for.
    [agency_key, spare_key].each do |key|
      envelope = parcel['envelopes'][kid(key)]
      expect(statement['envelopes'][kid(key)]).to eq(SealedEnvelope.digest(envelope))
      expect(
        SealedEnvelope.authentic?(
          envelope, sender: parcel['device_jwk'], context: answers_context(started)
        ),
      ).to eq(true)
      expect(
        open_sealed_envelope(
          envelope, private_key: key[:seal], context: answers_context(started)
        ),
      ).to eq(answers)

      # What the person agreed to share comes from Login.gov, sealed the same way.
      identity = parcel['identity_envelopes'][kid(key)]
      identity_context = [
        'login-notify/1', issuer, started[:subject], 'status', "form/#{started[:id]}/identity",
        kid(key)
      ].join("\n")
      expect(statement['identity'][kid(key)]).to eq(SealedEnvelope.digest(identity))
      expect(
        SealedEnvelope.authentic?(
          identity, sender: parcel['identity_signing_jwk'], context: identity_context
        ),
      ).to eq(true)
      expect(
        open_sealed_envelope(identity, private_key: key[:seal], context: identity_context),
      ).to eq(
        'given_name' => 'FAKEY',
        'family_name' => 'MCFAKERSON',
        'social_security_number' => '900661234',
      )
    end

    machine(:put, "/api/agency/form_submissions/#{started[:id]}/acknowledgement")
    expect(json).to include(status: 'acknowledged')
    submission = HostedFormSubmission.find_by(uuid: started[:id])
    expect(submission).to have_attributes(envelopes: nil, identity_envelopes: nil)
    machine(:get, "/api/agency/form_submissions/#{started[:id]}")
    expect(response).to have_http_status(:gone)

    # Staff ask a question, sealed to the phone with the key that came inside the answers.
    question_id = SecureRandom.uuid
    question = { 'kind' => 'question', 'ask' => 'Which days?' }
    portal(
      :put, "/api/agency/form_submissions/#{started[:id]}/messages/#{question_id}",
      signed_by: kid(agency_key),
      envelopes: { device => seal_message(started, question_id, question, to: :person) },
      copies: seal_copies(started, question_id, question)
    )
    expect(response).to have_http_status(:created)
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to eq([user.last_sign_in_email_address.email])
    expect(mail.subject).to eq(t('user_mailer.hosted_form_message.subject'))
    expect(mail.html_part.body.to_s).to_not include('Sample Agency', 'Weekly claim')

    person(:get, '/api/form_submissions')
    expect(json[:submissions].sole).to include(id: started[:id], messages_waiting: 1)
    person(:get, "/api/form_submissions/#{started[:id]}/messages")
    received = json[:messages].sole
    expect(received[:signed_by]).to eq(kid(agency_key))
    expect(received).to_not have_key(:copies)
    expect(
      open_sealed_envelope(
        received[:envelopes][device.to_sym],
        private_key: phone_opener, context: message_context(started, question_id, to: :person),
      ),
    ).to eq(question)
    person(:delete, "/api/form_submissions/#{started[:id]}/messages/#{question_id}")
    expect(response).to have_http_status(:no_content)
    expect(HostedFormMessage.find_by(uuid: question_id).envelopes).to be_nil

    # The person answers, sealed to the keys the agency has now.
    answer_id = SecureRandom.uuid
    person(
      :put, "/api/form_submissions/#{started[:id]}/messages/#{answer_id}",
      {
        envelopes: [agency_key, spare_key].to_h do |key|
          [kid(key), SealedEnvelope.seal(
            { text: 'Monday' },
            recipient: public_jwk_for(key[:seal]), signing_key: phone_signer,
            context: message_context(started, answer_id, to: :agency)
          )]
        end,
      }
    )
    expect(response).to have_http_status(:created)

    portal(:get, "/api/agency/form_submissions/#{started[:id]}/messages")
    expect(json[:sent].sole).to include(id: question_id, collected_at: be_present)
    expect(
      open_sealed_envelope(
        json[:sent].sole[:copies][kid(spare_key).to_sym],
        private_key: spare_key[:seal],
        context: message_context(started, question_id, to: :person),
      ),
    ).to eq(question)
    expect(
      open_sealed_envelope(
        json[:messages].sole[:envelopes][kid(spare_key).to_sym],
        private_key: spare_key[:seal],
        context: message_context(started, answer_id, to: :agency),
      ),
    ).to eq('text' => 'Monday')
    [answer_id, question_id].each do |id|
      portal(:delete, "/api/agency/form_submissions/#{started[:id]}/messages/#{id}")
      expect(response).to have_http_status(:no_content)
    end
    expect(HostedFormMessage.pluck(:envelopes, :copies)).to eq([[nil, nil], [nil, nil]])

    events = %i[
      hosted_form_keys_updated hosted_form_published hosted_form_started hosted_form_submitted
      hosted_form_picked_up hosted_form_acknowledged hosted_form_message_sent
    ]
    expect(analytics.events.keys).to include(*events)
    logged = analytics.events.values_at(*events).to_json
    expect(logged).to_not match(/fakey|mcfakerson|900-?66|which days|monday/i)
    expect(logged).to_not include(started[:subject])
  end

  context 'when the feature is off' do
    let(:enabled) { false }

    it 'answers every endpoint with a 404' do
      get "/api/forms/#{form_id}"
      expect(response).to have_http_status(:not_found)
      person(:post, "/api/forms/#{form_id}/submissions")
      expect(response).to have_http_status(:not_found)
      person(:get, '/api/form_submissions')
      expect(response).to have_http_status(:not_found)
      portal(:put, "/api/agency/forms/#{form_id}", version:)
      expect(response).to have_http_status(:not_found)
      machine(:get, '/api/agency/form_submissions')
      expect(response).to have_http_status(:not_found)
    end
  end

  it 'answers JSON of the wrong shape with an error' do
    set_up_form
    sign_in_user(user)
    started = started_submission
    answers = "/api/form_submissions/#{started[:id]}"
    message = "/messages/#{SecureRandom.uuid}"
    signer = public_jwk_for(phone_signer)
    junk = [
      nil, 1.5, 'text', [], [1], [1, 'text'], [[1, 2]], [{ a: 1 }, { b: 2 }],
      { a: 1 }, { a: [1] }, { a: { b: [1] } }
    ]

    junk.each do |value|
      [
        -> { person(:post, "/api/forms/#{form_id}/submissions", { version: value }) },
        -> { start(consent: value) },
        -> { person(:put, answers, { device: value, envelopes: value }) },
        -> { person(:put, answers, { device: signer, envelopes: { kid(agency_key) => value } }) },
        -> { portal(:put, "/api/agency/forms/#{SecureRandom.uuid}", version: value) },
        *(version.keys - [:sign_in_again, :prefill]).map do |name|
          lambda do
            portal(:put, "/api/agency/forms/#{form_id}", version: version.merge(name => value))
          end
        end,
        -> { portal(:put, '/api/agency/form_keys', current: value, spare: value) },
        lambda do
          portal(:put, '/api/agency/form_keys', current: { seal: value, sign: value })
        end,
      ].each do |send_junk|
        send_junk.call
        expect(response.status).to be_between(400, 499), "#{value.inspect}: #{response.body}"
      end
    end

    send_answers(started)
    junk.each do |value|
      person(:put, "#{answers}#{message}", { envelopes: value })
      expect(response).to have_http_status(:unprocessable_content)
      machine(
        :put, "/api/agency/form_submissions/#{started[:id]}#{message}",
        { signed_by: value, envelopes: value }
      )
      expect(response).to have_http_status(:unprocessable_content)
      [:form, :status, :after].each do |filter|
        machine(:get, '/api/agency/form_submissions', { filter => value })
        expect(response).to have_http_status(:ok)
      end
    end
    expect(HostedFormKey.published_for(issuer).pluck('kid')).to eq(
      [kid(agency_key), kid(spare_key)],
    )
  end

  describe 'getting a form' do
    it 'does not say why a form is not there' do
      get "/api/forms/#{SecureRandom.uuid}"
      expect(response).to have_http_status(:not_found)

      set_up_form
      allow(IdentityConfig.store).to receive(:hosted_forms_allowed_issuers).and_return([])
      get "/api/forms/#{form_id}"
      expect(response).to have_http_status(:not_found)
    end

    it 'says when the agency has retired it' do
      set_up_form
      portal(:put, "/api/agency/forms/#{form_id}", retired: true)
      get "/api/forms/#{form_id}"

      expect(response).to have_http_status(:gone)
      expect(json).to eq(error: 'retired')
    end

    it 'gives the newest version' do
      set_up_form
      publish(number: 2, retention_days: 7)
      get "/api/forms/#{form_id}"

      expect(json).to include(version: 2, retention_days: 7)
    end
  end

  describe 'starting a form' do
    before { set_up_form }

    def expect_refusal(error, status, **details)
      expect(response).to have_http_status(status), response.body
      expect(json).to include(error:, **details)
      expect(HostedFormSubmission.count).to eq(0)
      expect(analytics).to have_logged_event(
        :hosted_form_started, hash_including(success: false, error:)
      )
    end

    it 'needs someone signed in' do
      start

      expect(response).to have_http_status(:unauthorized)
      expect(json).to eq(error: 'unauthorized')
    end

    it 'needs a verified identity and says where to get one' do
      sign_in_user(create(:user, :fully_registered, password:))
      start

      expect_refusal('identity_verification_needed', :forbidden, url: idv_url)
    end

    it 'sends someone whose verification is unfinished to finish it' do
      sign_in_user(create(:user, :fully_registered, :with_pending_gpo_profile, password:))
      start

      expect_refusal(
        'identity_verification_needed', :forbidden, url: idv_verify_by_mail_enter_code_url
      )
    end

    it 'sends someone who reset their password to get their information back' do
      sign_in_user(create(:user, :deactivated_password_reset_profile, password:))
      start

      expect_refusal('identity_verification_needed', :forbidden, url: reactivate_account_url)
    end

    it 'takes anyone signed in when the form does not need more, and says so' do
      publish(
        number: 2,
        acr_values: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
        prefill: ['email'],
        definition: {
          '$schema': HostedFormPublishForm::SCHEMA,
          name: 'Ask a question',
          fields: [{ name: 'question', type: 'text' }],
        }.to_json,
      )
      sign_in_user(user)
      start(version: 2, consent: ['email'])
      expect(response).to have_http_status(:created)
      expect(json[:prefill]).to eq(email: user.last_sign_in_email_address.email)

      send_answers(json)
      statement, = JWT.decode(json[:statement], nil, false)
      expect(statement).to include('acr' => Saml::Idp::Constants::IAL_AUTH_ONLY_ACR)
      # An agency that didn't ask isn't told that the person has verified their identity.
      expect(statement).to_not have_key('verified_at')
    end

    it 'needs the password when the person’s information is locked' do
      sign_in_user(user)
      allow_any_instance_of(Pii::Cacher).to receive(:fetch).and_return(nil)
      start

      expect_refusal('password_needed', :forbidden, url: capture_password_url)
    end

    it 'needs a second factor when the device was remembered' do
      sign_in_user(user)
      allow_any_instance_of(AuthMethodsSession).to receive(:last_auth_event).and_return(
        { auth_method: TwoFactorAuthenticatable::AuthMethod::REMEMBER_DEVICE },
      )
      start

      expect_refusal(
        'second_factor_needed', :forbidden, url: user_two_factor_authentication_url
      )
    end

    it 'can ask everyone to sign in again' do
      publish(number: 2, sign_in_again: true)
      sign_in_user(user)
      start(version: 2)
      expect(response).to have_http_status(:created)

      HostedFormSubmission.delete_all
      allow(IdentityConfig.store).to receive(:reauthn_window).and_return(60)
      travel(61.seconds) { start(version: 2) }
      expect_refusal('sign_in_again', :forbidden)
    end

    it 'needs the person to agree to exactly what the form shares' do
      sign_in_user(user)

      [nil, [], %w[given_name], version[:prefill] + ['address'], 'given_name'].each do |consent|
        start(consent:)
        expect_refusal('consent_needed', :unprocessable_content, prefill: version[:prefill])
      end
    end

    it 'does not take consent for a version the person has not seen' do
      publish(number: 2)
      sign_in_user(user)
      start(version: 1)

      expect_refusal('version_changed', :conflict, version: 2)
    end

    it 'does not take a retired form, or one from an agency that is no longer allowed' do
      sign_in_user(user)
      portal(:put, "/api/agency/forms/#{form_id}", retired: true)
      start
      expect_refusal('retired', :gone)

      publish
      allow(IdentityConfig.store).to receive(:hosted_forms_allowed_issuers).and_return([])
      start
      expect_refusal('not_found', :not_found)
    end

    it 'does not take someone who may not use the agency or whose account is suspended' do
      sign_in_user(user)
      restriction = user.sign_in_restrictions.create!(service_provider: issuer)
      start
      expect_refusal('not_found', :not_found)

      restriction.destroy!
      user.update!(suspended_at: Time.zone.now)
      start
      expect_refusal('account_suspended', :forbidden, url: user_please_call_url)
    end

    it 'limits how many one person can start' do
      allow(IdentityConfig.store).to receive(:hosted_form_submission_max_attempts).and_return(2)
      sign_in_user(user)
      2.times { start }
      expect(response).to have_http_status(:created)
      start

      expect(response).to have_http_status(:too_many_requests)
      expect(json).to eq(error: 'rate_limited')
    end

    it 'limits how many each form and each agency take in a minute' do
      sign_in_user(user)
      %i[
        hosted_forms_submissions_per_form_per_minute hosted_forms_submissions_per_agency_per_minute
      ].each do |limit|
        allow(IdentityConfig.store).to receive(limit).and_return(0)
        start
        expect(response).to have_http_status(:too_many_requests)
        expect(response.headers['Retry-After']).to eq('60')
        allow(IdentityConfig.store).to receive(limit).and_return(1000)
      end
    end

    it 'needs a CSRF token' do
      sign_in_user(user)
      allow_any_instance_of(ActionController::Base).to receive(:protect_against_forgery?)
        .and_return(true)
      start
      expect(response).to have_http_status(:unprocessable_content)
      expect(json).to eq(error: 'csrf')

      get '/api/form_submissions'
      post(
        "/api/forms/#{form_id}/submissions",
        params: { version: 1, consent: version[:prefill] }.to_json,
        headers: {
          'Content-Type' => 'application/json',
          'X-CSRF-Token' => response.headers['X-CSRF-Token'],
        },
      )
      expect(response).to have_http_status(:created)
    end
  end

  describe 'sending the answers' do
    before do
      set_up_form
      sign_in_user(user)
    end

    def expect_refusal(started, error, status)
      expect(response).to have_http_status(status), response.body
      expect(json).to eq(error:)
      expect(HostedFormSubmission.find_by(uuid: started[:id])).to have_attributes(
        status: 'started', envelopes: nil, statement: nil,
      )
      expect(analytics).to have_logged_event(
        :hosted_form_submitted, hash_including(success: false, error:)
      )
    end

    it 'gives the same receipt when the phone sends the same thing again' do
      started = started_submission
      envelopes = seal_answers(started)
      send_answers(started, envelopes:)
      receipt = json
      send_answers(started, envelopes:)

      expect(response).to have_http_status(:ok)
      expect(json).to eq(receipt)

      send_answers(started, envelopes: seal_answers(started, body: { other: 1 }))
      expect(response).to have_http_status(:conflict)
      expect(json).to eq(error: 'already_sent')
    end

    it 'does not take answers that are not sealed' do
      started = started_submission
      [
        nil,
        {},
        { kid(agency_key) => { record: { worked: true } } },
        seal_answers(started).transform_values { |envelope| envelope.merge(note: 'plain') },
      ].each do |envelopes|
        send_answers(started, envelopes:)
        expect_refusal(started, 'invalid_envelope', :unprocessable_content)
      end
    end

    it 'does not take answers sealed for something else or by someone else' do
      started = started_submission
      other = started_submission

      send_answers(started, envelopes: seal_answers(other))
      expect_refusal(started, 'invalid_signature', :unprocessable_content)
      send_answers(started, envelopes: seal_answers(started, signer: new_sealing_key))
      expect_refusal(started, 'invalid_signature', :unprocessable_content)
      person(
        :put, "/api/form_submissions/#{started[:id]}",
        { device: { kty: 'RSA' }, envelopes: seal_answers(started) }
      )
      expect_refusal(started, 'invalid_device', :unprocessable_content)
    end

    it 'needs one envelope for each key' do
      started = started_submission
      send_answers(started, envelopes: seal_answers(started).slice(kid(agency_key)))

      expect_refusal(started, 'keys_changed', :conflict)
    end

    it 'does not take more than it should hold' do
      allow(IdentityConfig.store).to receive(:hosted_forms_max_envelope_bytes).and_return(2_000)
      started = started_submission
      send_answers(started, envelopes: seal_answers(started, body: { text: 'a' * 2_000 }))

      expect_refusal(started, 'too_large', :content_too_large)
    end

    it 'has the person start again when what they were told has changed' do
      started = started_submission
      set_keys(spare: { seal: new_sealing_key, sign: new_sealing_key })
      send_answers(started)
      expect_refusal(started, 'keys_changed', :conflict)

      started = started_submission
      user.active_profile.update!(verified_at: 1.minute.from_now)
      send_answers(started)
      expect_refusal(started, 'identity_changed', :conflict)

      started = started_submission
      portal(:put, "/api/agency/forms/#{form_id}", retired: true)
      send_answers(started)
      expect_refusal(started, 'retired', :conflict)
    end

    it 'does not take answers long after they were started' do
      started = started_submission
      HostedFormSubmission.find_by(uuid: started[:id]).update!(expires_at: 1.minute.ago)
      send_answers(started)

      expect_refusal(started, 'start_expired', :conflict)
    end

    it 'does not take them from someone who could not start now' do
      started = started_submission
      restriction = user.sign_in_restrictions.create!(service_provider: issuer)
      send_answers(started)
      expect_refusal(started, 'start_expired', :conflict)

      restriction.destroy!
      user.update!(suspended_at: Time.zone.now)
      send_answers(started)
      expect_refusal(started, 'start_expired', :conflict)
    end

    it 'still takes answers to the version the person started, once there is a newer one' do
      started = started_submission
      publish(number: 2)
      send_answers(started)

      expect(response).to have_http_status(:ok)
      expect(json[:form]).to include(version: 1)
    end

    it 'does not let one person see or send another’s' do
      started = sent_submission
      reset!
      sign_in_user(create(:user, :proofed, password:))

      send_answers(started)
      expect(response).to have_http_status(:not_found)
      person(:get, '/api/form_submissions')
      expect(json).to eq(submissions: [])
      person(:get, "/api/form_submissions/#{started[:id]}/messages")
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'collecting as an agency' do
    let!(:started) do
      set_up_form
      sign_in_user(user)
      sent_submission
    end
    let(:path) { "/api/agency/form_submissions/#{started[:id]}" }

    it 'does not delete what nobody has picked up' do
      machine(:put, "#{path}/acknowledgement")
      expect(response).to have_http_status(:conflict)
      expect(json).to eq(error: 'not_picked_up')

      machine(:get, path)
      2.times { machine(:put, "#{path}/acknowledgement") }
      expect(response).to have_http_status(:ok)
      expect(analytics.events[:hosted_form_acknowledged].size).to eq(1)
    end

    it 'says so when the answers waited too long' do
      ExpireHostedFormSubmissionsJob.perform_now(31.days.from_now)

      machine(:get, '/api/agency/form_submissions', { status: 'expired' })
      expect(json[:submissions].sole).to include(id: started[:id], expired_at: be_present)
      machine(:get, path)
      expect(response).to have_http_status(:gone)
      expect(json).to eq(error: 'expired')
      machine(:put, "#{path}/acknowledgement")
      expect(response).to have_http_status(:gone)
      person(:get, '/api/form_submissions')
      expect(json[:submissions].sole).to include(status: 'expired')
    end

    it 'keeps each agency to its own' do
      other = 'urn:gov:example:other'
      create(:service_provider, :active, issuer: other, certs: ['saml_test_sp'], pkce: nil)
      allow(IdentityConfig.store).to receive(:client_credentials_clients).and_return(
        [{ 'issuer' => other, 'scopes' => ['forms'], 'audiences' => ["#{root}api/agency"] }],
      )
      token = machine_token(client_id: other)

      machine(:get, '/api/agency/form_submissions', token:)
      expect(json[:submissions]).to eq([])
      machine(:get, '/api/agency/form_submissions', { issuer: }, token:)
      expect(json[:submissions]).to eq([])
      machine(:get, path, token:)
      expect(response).to have_http_status(:not_found)
      machine(:put, "#{path}/acknowledgement", token:)
      expect(response).to have_http_status(:not_found)
      machine(:get, "#{path}/messages", token:)
      expect(response).to have_http_status(:not_found)
    end

    it 'still lets an agency that was taken off the list collect what it has' do
      allow(IdentityConfig.store).to receive(:hosted_forms_allowed_issuers).and_return([])
      machine(:get, path)

      expect(response).to have_http_status(:ok)
    end

    it 'goes through a long list a page at a time' do
      stub_const('Api::HostedForms::Agency::SubmissionsController::PAGE_SIZE', 2)
      first = HostedFormSubmission.find_by(uuid: started[:id])
      first.update!(submitted_at: 1.hour.ago)
      later = [3, 2, 1].map do |minutes|
        create(
          :hosted_form_submission, :submitted,
          hosted_form_version: first.hosted_form_version, submitted_at: minutes.minutes.ago
        )
      end

      machine(:get, '/api/agency/form_submissions', { form: form_id })
      expect(json[:submissions].pluck(:id)).to eq([first.uuid, later[0].uuid])
      machine(:get, '/api/agency/form_submissions', { form: form_id, after: json[:next] })
      expect(json[:submissions].pluck(:id)).to eq([later[1].uuid, later[2].uuid])
      expect(json[:next]).to be_nil
      machine(:get, '/api/agency/form_submissions', { form: SecureRandom.uuid })
      expect(json[:submissions]).to eq([])
    end

    it 'needs a machine token for this API, with the scope for forms' do
      [
        'nonsense',
        machine_token(audience: 'https://api.example.gov'),
        machine_token(scopes: ['records:read']),
        machine_token(client_id: 'urn:gov:example:unknown'),
      ].each do |token|
        machine(:get, path, token:)
        expect(response).to have_http_status(:unauthorized)
        expect(response.headers['WWW-Authenticate']).to include('invalid_token')
      end

      get path
      expect(response).to have_http_status(:unauthorized)
      get path, params: { issuer: }, headers: { 'X-LOGIN-DASHBOARD-TOKEN' => 'wrong' }
      expect(response).to have_http_status(:unauthorized)
    end

    it 'limits how often an agency can call' do
      allow(IdentityConfig.store).to receive(:hosted_forms_agency_requests_per_minute).and_return(1)
      2.times { machine(:get, '/api/agency/form_submissions') }

      expect(response).to have_http_status(:too_many_requests)
    end

    it 'only lets the Partner Portal publish and change keys' do
      machine(:put, "/api/agency/forms/#{form_id}", { retired: true })
      expect(response).to have_http_status(:forbidden)
      machine(:put, '/api/agency/form_keys', { current: public_halves(spare_key) })
      expect(response).to have_http_status(:forbidden)
      portal(:put, '/api/agency/form_keys', issuer: 'urn:gov:example:unknown')
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'messages' do
    let!(:started) do
      set_up_form
      sign_in_user(user)
      sent_submission
    end
    let(:message_id) { SecureRandom.uuid }
    let(:path) { "/api/agency/form_submissions/#{started[:id]}/messages/#{message_id}" }
    let(:envelopes) { { device => seal_message(started, message_id, { a: 1 }, to: :person) } }

    it 'takes the same message twice and another one under its ID never' do
      2.times { machine(:put, path, { signed_by: kid(agency_key), envelopes: }) }
      expect(response).to have_http_status(:ok)
      expect(ActionMailer::Base.deliveries.count { |mail| mail.subject.include?('form') }).to eq(1)

      other = { device => seal_message(started, message_id, { a: 2 }, to: :person) }
      machine(:put, path, { signed_by: kid(agency_key), envelopes: other })
      expect(response).to have_http_status(:conflict)
      expect(json).to eq(error: 'id_taken')
    end

    it 'emails once a day at most about messages the person has not opened' do
      emails = -> { ActionMailer::Base.deliveries.count { |mail| mail.subject.include?('form') } }
      write = lambda do |id = SecureRandom.uuid|
        sealed = { device => seal_message(started, id, { a: 1 }, to: :person) }
        machine(
          :put, path.sub(message_id, id), { signed_by: kid(agency_key), envelopes: sealed }
        )
        expect(response).to have_http_status(:created)
        id
      end

      written = Array.new(2) { write.call }
      expect(emails.call).to eq(1)

      written.each do |id|
        person(:delete, "/api/form_submissions/#{started[:id]}/messages/#{id}")
      end
      write.call
      expect(emails.call).to eq(2)

      # An agency's system has no session, and the person's would have timed out by then.
      reset!
      travel(25.hours) { write.call }
      expect(emails.call).to eq(3)
    end

    it 'only takes one the phone will be able to trust' do
      machine(:put, path, { signed_by: kid(spare_key), envelopes: })
      expect(json).to eq(error: 'invalid_signature')
      machine(:put, path, { signed_by: 'unknown', envelopes: })
      expect(json).to eq(error: 'unknown_key')
      machine(
        :put, path, { signed_by: kid(agency_key), envelopes: { other: envelopes[device] } }
      )
      expect(json).to eq(error: 'keys_changed')
      machine(
        :put, path.sub(message_id, 'identity'), { signed_by: kid(agency_key), envelopes: }
      )
      expect(json).to eq(error: 'invalid_id')
      expect(HostedFormMessage.count).to eq(0)
    end

    it 'has less room for a message than for answers, whoever writes it' do
      long = { text: 'a' * IdentityConfig.store.hosted_forms_max_message_bytes }
      sealed = { device => seal_message(started, message_id, long, to: :person) }
      machine(:put, path, { signed_by: kid(agency_key), envelopes: sealed })
      expect(response).to have_http_status(:content_too_large)
      expect(json).to eq(error: 'too_large')

      copies = seal_copies(started, message_id, long)
      machine(:put, path, { signed_by: kid(agency_key), envelopes:, copies: })
      expect(json).to eq(error: 'too_large')

      sealed = [agency_key, spare_key].to_h do |key|
        [kid(key), seal_message(started, message_id, long, to: :agency)]
      end
      person(
        :put, "/api/form_submissions/#{started[:id]}/messages/#{message_id}", { envelopes: sealed }
      )
      expect(json).to eq(error: 'too_large')
      expect(HostedFormMessage.count).to eq(0)
    end

    it 'keeps the agency’s own copies until it has saved them' do
      copies = seal_copies(started, message_id, { a: 1 })
      machine(
        :put, path,
        { signed_by: kid(agency_key), envelopes:, copies: copies.slice(kid(agency_key)) }
      )
      expect(json).to eq(error: 'keys_changed')
      machine(:put, path, { signed_by: kid(spare_key), envelopes:, copies: })
      expect(json).to eq(error: 'invalid_signature')
      expect(HostedFormMessage.count).to eq(0)

      machine(:put, path, { signed_by: kid(agency_key), envelopes:, copies: })
      expect(response).to have_http_status(:created)
      machine(:delete, path)

      # The person still gets the message.
      expect(HostedFormMessage.sole).to have_attributes(
        copies: nil, envelopes: be_present, collected_at: nil,
      )
      person(:get, '/api/form_submissions')
      expect(json[:submissions].sole).to include(messages_waiting: 1)
    end

    it 'does not let a person delete the agency’s copies' do
      copies = seal_copies(started, message_id, { a: 1 })
      machine(:put, path, { signed_by: kid(agency_key), envelopes:, copies: })
      person(:delete, "/api/form_submissions/#{started[:id]}/messages/#{message_id}")

      expect(HostedFormMessage.sole).to have_attributes(
        copies: be_present, envelopes: nil, collected_at: be_present,
      )
    end

    it 'stops once the answers have expired' do
      ExpireHostedFormSubmissionsJob.perform_now(31.days.from_now)
      machine(:put, path, { signed_by: kid(agency_key), envelopes: })

      expect(response).to have_http_status(:gone)
      expect(json).to eq(error: 'closed')
    end

    it 'limits how many a person can write' do
      allow(IdentityConfig.store).to receive(:hosted_form_message_max_attempts).and_return(1)
      2.times do
        person(:put, "/api/form_submissions/#{started[:id]}/messages/#{message_id}", {})
      end

      expect(response).to have_http_status(:too_many_requests)
    end

    it 'still takes the agency’s words when the account is gone, and tells nobody' do
      user.destroy!
      expect(HostedFormSubmission.find_by(uuid: started[:id])).to have_attributes(
        user_id: nil, envelopes: be_present,
      )
      expect { machine(:put, path, { signed_by: kid(agency_key), envelopes: }) }
        .to_not(change { ActionMailer::Base.deliveries.size })
      expect(response).to have_http_status(:created)
    end
  end
end
