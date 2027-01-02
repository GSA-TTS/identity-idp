require 'rails_helper'

RSpec.describe RecentIntegrationErrors do
  let(:issuer) { 'urn:gov:gsa:openidconnect:sp:test' }
  let(:enabled) { true }
  let(:errors) { described_class.new(issuer).all }

  before do
    allow(IdentityConfig.store).to receive_messages(
      recent_integration_errors_enabled: enabled,
      recent_integration_errors_days: 3,
    )
  end

  def record(
    error_details,
    step: :oidc_token_request,
    issuer: self.issuer,
    integration_exists: true
  )
    described_class.record(step:, issuer:, integration_exists:, error_details:)
  end

  def everything_stored
    REDIS_THROTTLE_POOL.with do |client|
      client.keys('recent-integration-errors:*').index_with { |key| client.hgetall(key) }
    end
  end

  it 'counts each kind of error, most recent first' do
    travel_to(Time.utc(2026, 12, 1, 10)) do
      2.times { record({ code: { expired_code: true } }) }
    end
    travel_to(Time.utc(2026, 12, 2, 11)) do
      record({ code: { expired_code: true } })
    end
    travel_to(Time.utc(2026, 12, 2, 12)) do
      record({ state: { blank: true, too_short: true } }, step: :oidc_request_authorization)

      expect(errors).to contain_exactly(
        {
          step: 'oidc_request_authorization',
          parameter: 'state',
          type: 'blank',
          message: 'is missing',
          documentation_url: nil,
          count: 1,
          last_seen_at: '2026-12-02T12:00:00Z',
        },
        hash_including(type: 'too_short', message: 'is too short (minimum is 22 characters)'),
        {
          step: 'oidc_token_request',
          parameter: 'code',
          type: 'expired_code',
          message: 'is expired.',
          documentation_url: 'https://developers.login.gov/support/#token-expired',
          count: 3,
          last_seen_at: '2026-12-02T11:00:00Z',
        },
      )
      expect(errors.last[:type]).to eq('expired_code')
    end
  end

  it 'forgets errors after a few days' do
    travel_to(Time.utc(2026, 12, 1, 10)) { record({ code: { expired_code: true } }) }

    travel_to(Time.utc(2026, 12, 3, 23)) do
      expect(described_class.new(issuer).all.length).to eq(1)
    end
    travel_to(Time.utc(2026, 12, 4, 0)) do
      expect(described_class.new(issuer).all).to eq([])
    end
  end

  it 'has Redis delete the errors' do
    record({ code: { expired_code: true } })

    ttl = REDIS_THROTTLE_POOL.with { |client| client.ttl(everything_stored.keys.first) }
    expect(ttl).to be_within(5).of(3.days.to_i)
  end

  it 'keeps the errors of each app apart' do
    record({ code: { expired_code: true } }, issuer: 'another-app')

    expect(errors).to eq([])
  end

  it 'gives messages in English when the request was in another language' do
    I18n.with_locale(:es) { record({ code: { expired_code: true } }) }

    expect(I18n.with_locale(:es) { errors.first[:message] }).to eq('is expired.')
  end

  it 'uses the SAML message for a SAML request' do
    record({ service_provider: { invalid_signature: true } }, step: :saml_auth_request)
    record({ client_assertion: { invalid_signature: true } })

    expect(errors.pluck(:documentation_url)).to contain_exactly(
      'https://developers.login.gov/support/#saml-signature',
      'https://developers.login.gov/support/#invalid-token-signature',
    )
  end

  it 'has a message for every type of error it stores' do
    described_class::TYPES.each do |type|
      %i[oidc_token_request saml_auth_request].each do |step|
        record({ code: { type => true } }, step:)
      end
    end

    expect(errors.length).to eq(described_class::TYPES.length * 2)
    expect(errors.pluck(:message)).to all(be_present)
    expect(errors.pluck(:message).join).to_not match(/translation missing|%\{/i)
  end

  it 'stores nothing that it does not know' do
    record(
      { 'person@example.com' => { 'Invalid subject, received person@example.com' => true } },
      step: 'person@example.com',
    )

    expect(everything_stored.to_s).to_not include('person@example.com')
    expect(errors).to match(
      [
        hash_including(
          step: 'other',
          parameter: nil,
          type: 'other',
          message: 'Login.gov rejected the request for another reason.',
        ),
      ],
    )
  end

  it 'stores nothing for an app that does not exist' do
    record({ code: { expired_code: true } }, integration_exists: false)
    record({ code: { expired_code: true } }, issuer: nil)

    expect(everything_stored).to eq({})
  end

  it 'does not stop a sign-in when Redis is down' do
    nothing_listening = ConnectionPool.new(size: 1) { Redis.new(url: 'redis://localhost:1') }
    stub_const('REDIS_THROTTLE_POOL', nothing_listening)
    expect(NewRelic::Agent).to receive(:notice_error).with(kind_of(Redis::BaseError))

    expect { record({ code: { expired_code: true } }) }.to_not raise_error
  end

  context 'when the setting is off' do
    let(:enabled) { false }

    it 'stores nothing' do
      record({ code: { expired_code: true } })

      expect(everything_stored).to eq({})
    end
  end
end
