require 'rails_helper'

RSpec.describe 'Recording the errors in sign-in requests' do
  include SamlAuthHelper

  let(:issuer) { 'urn:gov:gsa:openidconnect:sp:server' }
  let(:service_provider) { ServiceProvider.find_by(issuer:) }
  let(:errors) { RecentIntegrationErrors.new(issuer).all }

  before do
    allow(IdentityConfig.store).to receive(:recent_integration_errors_enabled).and_return(true)
  end

  def everything_stored
    REDIS_THROTTLE_POOL.with do |client|
      client.keys('recent-integration-errors:*').map { |key| client.hgetall(key) }
    end.to_s
  end

  it 'records an authorization request' do
    get openid_connect_authorize_path, params: {
      client_id: issuer,
      redirect_uri: 'https://wrong.example.com/person@example.com',
    }

    expect(errors).to include(
      hash_including(
        step: 'oidc_request_authorization',
        parameter: 'redirect_uri',
        type: 'redirect_uri_no_match',
        documentation_url: 'https://developers.login.gov/support/#oidc-redirect-match',
      ),
      hash_including(parameter: 'state', type: 'blank'),
    )
    expect(everything_stored).to_not include('person@example.com')
  end

  it 'records a logout request' do
    get openid_connect_logout_path, params: {
      client_id: issuer,
      post_logout_redirect_uri: 'https://wrong.example.com',
    }

    expect(errors).to match(
      [hash_including(step: 'oidc_logout_requested', type: 'redirect_uri_no_match')],
    )
  end

  it 'does not keep what a client assertion says, which its message repeats' do
    identity = create(:service_provider_identity, service_provider: issuer, session_uuid: 'a-code')
    create(:user, identities: [identity])
    private_key = OpenSSL::PKey::RSA.new(Rails.root.join('keys', 'saml_test_sp.key').read)
    assertion = JWT.encode({ iss: issuer, sub: 'person@example.com' }, private_key, 'RS256')
    logged_events = []
    allow_any_instance_of(Analytics).to receive(:sp_integration_errors_present) do |_, **event|
      logged_events << event
    end

    post api_openid_connect_token_path, params: {
      grant_type: 'authorization_code',
      code: 'a-code',
      client_assertion_type: OpenidConnectTokenForm::CLIENT_ASSERTION_TYPE,
      client_assertion: assertion,
    }

    expect(logged_events.first[:error_details].join).to include('person@example.com')
    expect(errors).to match(
      [
        hash_including(
          step: 'oidc_token_request',
          parameter: 'client_assertion',
          type: 'invalid_signature',
        ),
      ],
    )
    expect(everything_stored).to_not include('person@example.com')
  end

  it 'records a SAML request' do
    get saml_authn_request_url(
      overrides: {
        issuer: sp1_issuer,
        authn_context: 'http://idmanagement.gov/ns/assurance/loa/5',
      },
    )

    expect(RecentIntegrationErrors.new(sp1_issuer).all).to match(
      [hash_including(step: 'saml_auth_request', type: 'unauthorized_authn_context')],
    )
  end
end
