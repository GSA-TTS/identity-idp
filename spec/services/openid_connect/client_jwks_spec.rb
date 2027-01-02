require 'rails_helper'

RSpec.describe OpenidConnect::ClientJwks do
  subject(:client_jwks) { described_class.new(service_provider) }

  let(:jwks_uri) { 'https://app.agency.gov/jwks.json' }
  let(:service_provider) do
    build(:service_provider, jwks_uri:, redirect_uris: ['https://app.agency.gov/callback'])
  end
  let(:allowed_issuers) { [service_provider.issuer] }
  let(:old_key) { OpenSSL::PKey::RSA.new(2048) }
  let(:new_key) { OpenSSL::PKey::RSA.new(2048) }

  before do
    allow(IdentityConfig.store).to receive(:jwks_uri_allowed_issuers).and_return(allowed_issuers)
    allow(Resolv).to receive(:getaddresses).and_return(['8.8.8.8'])
    REDIS_POOL.with { |client| client.keys('client-jwks:*').each { |key| client.del(key) } }
  end

  def publish(uri: jwks_uri, **keys)
    jwks = keys.map { |kid, key| JWT::JWK.new(key.public_key, kid.to_s).export }
    stub_request(:get, uri).to_return(body: { keys: jwks }.to_json)
  end

  def pem(kid)
    client_jwks.public_key(kid)&.to_pem
  end

  it 'finds the key by its ID and keeps a copy' do
    request = publish(old: old_key, new: new_key)

    expect(pem('old')).to eq(old_key.public_key.to_pem)
    expect(pem('new')).to eq(new_key.public_key.to_pem)
    expect(request).to have_been_made.once
  end

  it 'reads the address again when it does not know the key ID' do
    publish(old: old_key)
    pem('old')
    publish(old: old_key, new: new_key)

    expect(pem('new')).to eq(new_key.public_key.to_pem)
  end

  it 'reads the address at most five times a minute, and keeps working with the copy' do
    freeze_time do
      request = publish(old: old_key)

      10.times { |i| expect(pem("made-up-#{i}")).to be_nil }

      expect(request).to have_been_made.times(5)
      expect(pem('old')).to eq(old_key.public_key.to_pem)
    end
  end

  it 'counts attempts that failed' do
    freeze_time do
      request = stub_request(:get, jwks_uri).to_return(status: 500)

      10.times { expect(pem('old')).to be_nil }

      expect(request).to have_been_made.times(5)
    end
  end

  it 'stops using a removed key after an hour' do
    publish(old: old_key)
    pem('old')
    publish(new: new_key)

    expect(pem('old')).to be_present
    travel_to(61.minutes.from_now) { expect(pem('old')).to be_nil }
  end

  it 'uses the last good copy when the address is down' do
    publish(old: old_key)
    pem('old')
    stub_request(:get, jwks_uri).to_return(status: 503)
    expect(Rails.logger).to receive(:info).with(
      {
        event: 'client_jwks_fetch',
        issuer: service_provider.issuer,
        success: false,
        error: 'answered with status 503',
      }.to_json,
    )

    travel_to(2.hours.from_now) { expect(pem('old')).to eq(old_key.public_key.to_pem) }
  end

  it 'keeps the copy for a day' do
    publish(old: old_key)
    pem('old')

    ttl = REDIS_POOL.with { |client| client.ttl(client.keys('client-jwks:*').sole) }
    expect(ttl).to be_within(5).of(1.day.to_i)
  end

  it 'does not use the copy of an earlier address' do
    publish(old: old_key)
    pem('old')
    service_provider.jwks_uri = 'https://app.agency.gov/new.json'
    publish(uri: service_provider.jwks_uri, new: new_key)

    expect(pem('old')).to be_nil
  end

  it 'makes no request without a usable key ID' do
    [nil, '', 1, 'a' * 257].each { |kid| expect(pem(kid)).to be_nil }
  end

  context 'when the app is not on the list' do
    let(:allowed_issuers) { [] }

    it 'makes no request' do
      expect(pem('old')).to be_nil
    end
  end

  context 'when the app has no address' do
    let(:jwks_uri) { nil }

    it 'makes no request' do
      expect(pem('old')).to be_nil
    end
  end
end
