require 'rails_helper'
require 'webauthn/fake_client'

# An agency's authorized employee verifies a person in front of them: the
# agent's phone and the person's own phone are two signed-in sessions.
RSpec.describe 'verifier agent API' do
  include PassportChipHelper

  let(:team_uuid) { 'team-uuid-1' }
  let(:enabled) { true }
  let(:attested) { true }
  let(:origin) { 'http://www.example.com' }
  let(:fake_client) { WebAuthn::FakeClient.new(origin) }
  let(:agent_user) { create(:user, :fully_registered, password: RequestHelper::VALID_PASSWORD) }
  let(:subject_user) { create(:user, :fully_registered, password: RequestHelper::VALID_PASSWORD) }
  let!(:agent) { create(:verifier_agent, user: agent_user, team_uuid:) }
  let(:country_key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:country_certificate) do
    passport_certificate(subject: '/C=US/CN=Sample CSCA', key: country_key)
  end
  let(:signer_key) { OpenSSL::PKey::EC.generate('prime256v1') }
  let(:signer_certificate) do
    passport_certificate(
      subject: '/C=US/CN=Sample Document Signer',
      key: signer_key,
      issuer_key: country_key,
      issuer: country_certificate,
    )
  end
  let(:chip_data_groups) do
    {
      1 => passport_data_group_1(passport_mrz(issuing_country: 'USA')),
      2 => 'portrait'.b,
      14 => passport_data_group_14_with_chip_authentication,
    }
  end
  let(:sod) do
    passport_security_object(data_groups: chip_data_groups, signer_key:, signer_certificate:)
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      verifier_agents_enabled: enabled,
      idv_proofing_agent_enabled: true,
      idv_proofing_agent_passport_enabled: true,
      verifier_agents_allowed_teams: [{ 'team_uuid' => team_uuid,
                                        'agency_name' => 'Sample Agency' }],
      passport_chip_csca_certificates: [country_certificate.to_pem],
    )
    allow_any_instance_of(Api::VerifierAgents::VerificationsController)
      .to receive(:app_attested?) { attested }
    allow(DocAuth::Dos::Requests::MrzRequest).to receive(:new).and_return(
      instance_double(
        DocAuth::Dos::Requests::MrzRequest,
        fetch: DocAuth::Response.new(success: true, extra: { vendor_name: 'DoS' }),
      ),
    )
  end

  def signed_in(user)
    open_session.tap do |session|
      session.extend(RequestHelper)
      session.sign_in_user(user)
    end
  end

  def json(session) = JSON.parse(session.response.body, symbolize_names: true)

  def send_json(session, method, path, body = {})
    session.get '/api/verifier_agent' if session.response.nil?
    token = session.response.headers['X-CSRF-Token']
    session.public_send(
      method, path,
      params: body.to_json,
      headers: { 'Content-Type' => 'application/json', 'X-CSRF-Token' => token }
    )
  end

  def register_passkey(user)
    created = fake_client.create(rp_id: 'www.example.com', user_verified: true)
    response = WebAuthn::AuthenticatorAttestationResponse.new(
      attestation_object: Base64.urlsafe_decode64(created['response']['attestationObject']),
      client_data_json: Base64.urlsafe_decode64(created['response']['clientDataJSON']),
    )
    create(
      :webauthn_configuration,
      user:,
      credential_id: Base64.strict_encode64(response.credential.id),
      credential_public_key: Base64.strict_encode64(response.credential.public_key),
      platform_authenticator: true,
    )
  end

  def assert_passkey(challenge, user_verified: true)
    asserted = fake_client.get(challenge:, rp_id: 'www.example.com', user_verified:)
    {
      credential_id: asserted['id'],
      authenticator_data: asserted['response']['authenticatorData'],
      client_data_json: asserted['response']['clientDataJSON'],
      signature: asserted['response']['signature'],
    }
  end

  def chip_evidence(nonce)
    {
      nonce:,
      passport_chip: {
        sod: Base64.strict_encode64(sod),
        data_groups: chip_data_groups.to_h { |n, c| [n.to_s, Base64.strict_encode64(c)] },
        device: { access: 'PACE', clone_checks: [{ method: 'Chip Authentication', ok: true }] },
      },
    }
  end

  it 'takes a person from consent to proofing, with the agent attesting by passkey' do
    analytics = FakeAnalytics.new
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(analytics)
    job_analytics = FakeAnalytics.new
    allow_any_instance_of(ProofingAgentJob).to receive(:analytics).and_return(job_analytics)
    register_passkey(agent_user)
    agent_session = signed_in(agent_user)
    person = signed_in(subject_user)

    agent_session.get '/api/verifier_agent'
    expect(json(agent_session)).to include(
      active: true,
      agent: include(agency: 'Sample Agency', location_id: 'LOC-0042'),
    )

    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    expect(agent_session.response).to have_http_status(:created)
    started = json(agent_session)
    expect(started[:consent][:code]).to match(/\A[A-Z0-9]{8}\z/)
    expect(started[:consent][:url]).to end_with("/verify/agent/#{started[:consent][:code]}")
    id = started[:id]

    send_json(agent_session, :get, "/api/verifier_agent/verifications/#{id}/evidence")
    expect(json(agent_session)).to eq(error: 'not_consented')

    person.get '/api/verifier_agent/consent', params: { code: started[:consent][:code] }
    expect(json(person)).to include(agency: 'Sample Agency', agent: { name: agent.name })
    send_json(person, :post, '/api/verifier_agent/consent', code: started[:consent][:code])
    expect(json(person)).to eq(verification_id: id, status: 'consented')

    agent_session.get "/api/verifier_agent/verifications/#{id}/evidence"
    nonce = json(agent_session)[:nonce]
    send_json(
      agent_session, :post, "/api/verifier_agent/verifications/#{id}/evidence",
      chip_evidence(nonce)
    )
    expect(json(agent_session)).to eq(
      status: 'evidence_verified',
      document: { type: 'passport', issuer: 'USA', expires_on: '2032-04-15' },
    )

    send_json(agent_session, :post, "/api/verifier_agent/verifications/#{id}/attestation/challenge")
    challenge = json(agent_session)
    expect(challenge).to include(user_verification: 'required', rp_id: 'www.example.com')

    send_json(
      agent_session, :post, "/api/verifier_agent/verifications/#{id}/attestation",
      face_matches: true, statement: 'in_person_v1', webauthn: assert_passkey(challenge[:challenge])
    )
    expect(json(agent_session)).to eq(status: 'awaiting_subject')

    person.get '/api/verifier_agent/subject', params: { verification_id: id }
    expect(json(person)).to include(status: 'awaiting_subject', document: { type: 'passport' })

    send_json(
      person, :post, '/api/verifier_agent/subject',
      verification_id: id,
      ssn: '900-12-3456',
      phone: '+12025550123',
      residential_address: {
        address1: '1 Sample St', city: 'Sample City', state: 'DC', zip_code: '20001'
      }
    )
    expect(person.response).to have_http_status(:accepted)

    agent_session.get "/api/verifier_agent/verifications/#{id}"
    body = json(agent_session)
    expect(body[:status]).to eq('verified')
    expect(body[:result]).to eq(success: true, reason: nil)
    expect(agent_session.response.body).not_to include('ERIKSSON', '900123456', '1 Sample St')
    expect(subject_user.reload.proofing_agent_user_awaiting_binding?).to eq(true)
    expect(ActionMailer::Base.deliveries.map(&:to).flatten).to include(subject_user.email)

    verification = VerifierAgentVerification.find_by(uuid: id)
    expect(verification).to have_attributes(
      subject_user_id: subject_user.id,
      attestation_statement: 'in_person_v1',
      document_type: 'passport',
      verification_pathway: 'non_biometric',
      comparison_method: 'visual_comparison_by_agent',
      attendance: 'on_site',
      agent_trained_on: agent.trained_on,
      risk_signals: ['rapid_comparison'],
    )
    expect(analytics).to have_logged_event(
      :verifier_agent_attestation_submitted,
      hash_including(
        success: true,
        verification_id: id,
        subject_user_id: subject_user.uuid,
        verification_pathway: 'non_biometric',
      ),
    )
    expect(job_analytics).to have_logged_event(
      'IdV: doc auth verify proofing results',
      hash_including(
        proofing_components: hash_including(
          verification_pathway: 'non_biometric',
          comparison_method: 'visual_comparison_by_agent',
        ),
      ),
    )
  end

  it 'refuses an attestation whose passkey did not verify the agent' do
    register_passkey(agent_user)
    agent_session = signed_in(agent_user)
    person = signed_in(subject_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    started = json(agent_session)
    send_json(person, :post, '/api/verifier_agent/consent', code: started[:consent][:code])
    agent_session.get "/api/verifier_agent/verifications/#{started[:id]}/evidence"
    nonce = json(agent_session)[:nonce]
    send_json(
      agent_session, :post, "/api/verifier_agent/verifications/#{started[:id]}/evidence",
      chip_evidence(nonce)
    )
    send_json(
      agent_session, :post,
      "/api/verifier_agent/verifications/#{started[:id]}/attestation/challenge"
    )
    challenge = json(agent_session)[:challenge]

    send_json(
      agent_session, :post, "/api/verifier_agent/verifications/#{started[:id]}/attestation",
      face_matches: true, statement: 'in_person_v1',
      webauthn: assert_passkey(challenge, user_verified: false)
    )

    expect(json(agent_session)).to eq(error: 'user_verification_required')
  end

  it 'refuses a chip read without its photo, which the agent must compare' do
    agent_session = signed_in(agent_user)
    person = signed_in(subject_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    started = json(agent_session)
    send_json(person, :post, '/api/verifier_agent/consent', code: started[:consent][:code])
    agent_session.get "/api/verifier_agent/verifications/#{started[:id]}/evidence"
    evidence = chip_evidence(json(agent_session)[:nonce])
    evidence[:passport_chip][:data_groups].delete('2')

    send_json(
      agent_session, :post, "/api/verifier_agent/verifications/#{started[:id]}/evidence", evidence
    )

    expect(json(agent_session)).to eq(error: 'portrait_missing')
  end

  context 'when the phone did not prove it runs the app' do
    let(:attested) { false }

    it 'refuses what it says it read, and asks the app to attest the nonce it was given' do
      agent_session = signed_in(agent_user)
      person = signed_in(subject_user)
      send_json(agent_session, :post, '/api/verifier_agent/verifications')
      started = json(agent_session)
      send_json(person, :post, '/api/verifier_agent/consent', code: started[:consent][:code])
      path = "/api/verifier_agent/verifications/#{started[:id]}/evidence"
      agent_session.get path
      nonce = json(agent_session)[:nonce]
      expect(agent_session.session[:app_attestation_challenge]).to include('value' => nonce)

      # A made-up document sent beside it does not excuse the chip read
      send_json(agent_session, :post, path, chip_evidence(nonce).merge(mock_document: { a: 1 }))

      expect(json(agent_session)).to eq(error: 'attestation')
      expect(VerifierAgentVerification.find_by(uuid: started[:id]).status).to eq('consented')
    end
  end

  it 'refuses an agent removed from the roster at the next step' do
    agent_session = signed_in(agent_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    id = json(agent_session)[:id]

    VerifierAgents::RosterUpdater.new(team_uuid:, agency_id: nil, agents: []).call

    agent_session.get "/api/verifier_agent/verifications/#{id}"
    expect(agent_session.response).to have_http_status(:forbidden)
    expect(json(agent_session)).to eq(error: 'not_an_agent')
    expect(VerifierAgentVerification.find_by(uuid: id).status).to eq('cancelled')
  end

  it 'lets the agent flag possible fraud, which ends the verification' do
    agent_session = signed_in(agent_user)
    person = signed_in(subject_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    started = json(agent_session)
    send_json(person, :post, '/api/verifier_agent/consent', code: started[:consent][:code])

    send_json(
      agent_session, :post, "/api/verifier_agent/verifications/#{started[:id]}/flag",
      reason: 'coercion_suspected'
    )

    expect(json(agent_session)).to eq(status: 'cancelled')
    expect(VerifierAgentVerification.find_by(uuid: started[:id])).to have_attributes(
      fraud_flag_reason: 'coercion_suspected',
    )
    person.get '/api/verifier_agent/subject', params: { verification_id: started[:id] }
    expect(json(person)[:status]).to eq('cancelled')
  end

  it 'tells an account that is not on a roster that it is not an agent' do
    person = signed_in(subject_user)
    person.get '/api/verifier_agent'
    expect(json(person)).to eq(active: false)
    send_json(person, :post, '/api/verifier_agent/verifications')
    expect(person.response).to have_http_status(:forbidden)
  end

  it 'refuses an agent whose training lapsed, and says why' do
    agent_session = signed_in(agent_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    id = json(agent_session)[:id]

    agent.update!(trained_on: 2.years.ago.to_date)

    agent_session.get '/api/verifier_agent'
    expect(json(agent_session)).to eq(active: false, reason: 'training_expired')
    agent_session.get "/api/verifier_agent/verifications/#{id}"
    expect(agent_session.response).to have_http_status(:forbidden)
    expect(json(agent_session)).to eq(error: 'training_expired')
  end

  context 'when agents must use a phone their agency manages' do
    let(:digests) { [Digest::SHA256.hexdigest('token-from-mdm')] }

    before do
      allow(IdentityConfig.store).to receive_messages(
        verifier_agents_managed_device_required: true,
        verifier_agents_allowed_teams: [{ 'team_uuid' => team_uuid,
                                          'agency_name' => 'Sample Agency',
                                          'managed_device_token_digests' => digests }],
      )
    end

    def status_with(token, session: signed_in(agent_user))
      session.get '/api/verifier_agent', headers: { 'X-Login-Managed-Device' => token }.compact
      json(session)
    end

    it 'lets the agent in only with the token from device management' do
      session = signed_in(agent_user)
      expect(status_with('token-from-mdm', session:)).to include(active: true)
      expect(status_with('another', session:)).to eq(active: false, reason: 'device_not_managed')
      expect(status_with(nil, session:)).to eq(active: false, reason: 'device_not_managed')
    end

    it 'refuses to start a verification from any other phone' do
      agent_session = signed_in(agent_user)
      send_json(agent_session, :post, '/api/verifier_agent/verifications')
      expect(agent_session.response).to have_http_status(:forbidden)
      expect(json(agent_session)).to eq(error: 'device_not_managed')
      expect(VerifierAgentVerification.count).to eq(0)
    end

    it 'says nothing about phones to someone on no roster' do
      person = signed_in(subject_user)
      person.get '/api/verifier_agent'
      expect(json(person)).to eq(active: false)
    end

    context 'with no token set for the team' do
      let(:digests) { [] }

      it 'refuses' do
        expect(status_with('token-from-mdm')).to eq(active: false, reason: 'device_not_managed')
      end
    end
  end

  it 'stops a verification whose phone number is on the agent’s account, telling neither side' do
    create(:phone_configuration, user: agent_user, phone: '+1 202-555-0188')
    verification = create(
      :verifier_agent_verification,
      verifier_agent: agent, agent_user:, subject_user:, status: 'awaiting_subject',
    )
    VerifierAgents::HeldEvidence.store(
      verification,
      first_name: 'ANNA', last_name: 'ERIKSSON', dob: '1974-08-12', id_type: 'passport',
      passport: {
        mrz: 'x', expiration_date: '2032-04-15', issue_date: nil, issuing_country_code: 'USA'
      }
    )
    allow_any_instance_of(Idv::ProofingAgent::AgentPiiForm).to receive(:submit)
      .and_return(FormResponse.new(success: true))
    expect(ProofingAgent::ProofUser).not_to receive(:new)
    person = signed_in(subject_user)

    send_json(
      person, :post, '/api/verifier_agent/subject',
      verification_id: verification.uuid, ssn: '900-12-3456', phone: '(202) 555-0188'
    )

    expect(person.response).to have_http_status(:accepted)
    expect(json(person)).to eq(status: 'failed')
    expect(verification.reload).to have_attributes(
      failure_reason: 'stopped_for_review', risk_signals: ['shared_phone'],
    )
    agent_session = signed_in(agent_user)
    agent_session.get "/api/verifier_agent/verifications/#{verification.uuid}"
    expect(json(agent_session)[:result]).to eq(success: false, reason: 'not_verified')
  end

  it 'does not let an agent verify themselves' do
    agent_session = signed_in(agent_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    code = json(agent_session)[:consent][:code]
    send_json(agent_session, :post, '/api/verifier_agent/consent', code:)
    expect(json(agent_session)).to eq(error: 'self')
  end

  it 'limits how many verifications one agent may start' do
    allow(IdentityConfig.store).to receive(:verifier_agents_per_agent_max_attempts).and_return(1)
    agent_session = signed_in(agent_user)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    expect(agent_session.response).to have_http_status(:created)
    send_json(agent_session, :post, '/api/verifier_agent/verifications')
    expect(agent_session.response).to have_http_status(:too_many_requests)
  end

  it 'asks to be signed in' do
    get '/api/verifier_agent'
    expect(response).to have_http_status(:unauthorized)
  end

  context 'when the feature is off' do
    let(:enabled) { false }

    it 'is not found' do
      person = signed_in(agent_user)
      person.get '/api/verifier_agent'
      expect(person.response).to have_http_status(:not_found)
    end
  end
end
