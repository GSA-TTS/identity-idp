require 'rails_helper'

RSpec.describe OpenidConnect::ClientJwksFetcher do
  subject(:fetch) { described_class.new(uri:, allowed_hosts: ['app.agency.gov']).fetch }

  let(:uri) { 'https://app.agency.gov/jwks.json' }
  let(:addresses) { ['8.8.8.8'] }
  let(:rsa) { OpenSSL::PKey::RSA.new(2048) }
  let(:jwk) { jwk_for(rsa) }
  let(:body) { { keys: [jwk] }.to_json }

  before { allow(Resolv).to receive(:getaddresses).with('app.agency.gov').and_return(addresses) }

  def jwk_for(key, **overrides)
    JWT::JWK.new(key.public_key, 'key-1').export.merge(use: 'sig', alg: 'RS256', **overrides)
  end

  def stub_address(**response)
    stub_request(:get, uri).to_return(status: 200, body:, **response)
  end

  it 'returns the keys, without members that are not used' do
    stub_address

    expect(fetch).to eq([JSON.parse(jwk.slice(:kty, :kid, :n, :e).to_json)])
  end

  it 'asks for an answer without compression, so the size limit counts what is sent' do
    request = stub_address
    fetch

    expect(request.with(headers: { 'Accept-Encoding' => 'identity' })).to have_been_made.once
  end

  describe 'the address' do
    {
      'http' => 'http://app.agency.gov/jwks.json',
      'another port' => 'https://app.agency.gov:8443/jwks.json',
      'a password' => 'https://user:pass@app.agency.gov/jwks.json',
      'another host' => 'https://other.agency.gov/jwks.json',
      'a host that only ends the same' => 'https://evilapp.agency.gov/jwks.json',
      'an IP address' => 'https://127.0.0.1/jwks.json',
      'a file' => 'file:///etc/passwd',
      'something that is not a URL' => 'https://app.agency.gov/a b',
    }.each do |description, address|
      context "with #{description}" do
        let(:uri) { address }

        it 'is refused before a request is made' do
          expect(SsrfFilter).not_to receive(:get)
          expect { fetch }.to raise_error(described_class::Error, /\Aaddress/)
        end
      end
    end

    %w[127.0.0.1 10.1.2.3 169.254.169.254 192.168.1.1 ::1 fd00::1 ::ffff:10.0.0.1].each do |ip|
      context "when the host has the private address #{ip}" do
        let(:addresses) { [ip] }

        it 'is refused before a request is made' do
          request = stub_address

          expect { fetch }.to raise_error(described_class::Error, /PrivateIPAddress/)
          expect(request).not_to have_been_made
        end
      end
    end

    it 'connects to the IP address that was checked' do
      stub_address
      expect(Net::HTTP).to receive(:start)
        .with('app.agency.gov', 443, hash_including(ipaddr: '8.8.8.8', use_ssl: true))
        .and_call_original

      fetch
    end
  end

  describe 'the answer' do
    it 'is refused when it is a redirect, which is not followed' do
      target = stub_request(:get, 'https://app.agency.gov/other')
      stub_address(status: 302, headers: { 'Location' => 'https://app.agency.gov/other' })

      expect { fetch }.to raise_error(described_class::Error, /TooManyRedirects/)
      expect(target).not_to have_been_made
    end

    it 'is refused when the status is not 200' do
      stub_address(status: 500)

      expect { fetch }.to raise_error(described_class::Error, 'answered with status 500')
    end

    it 'is refused when it is too large' do
      stub_address(body: { keys: [jwk], padding: 'a' * described_class::MAX_BYTES }.to_json)

      expect { fetch }.to raise_error(described_class::Error, /larger than/)
    end

    it 'is refused when it is not a set of keys' do
      ['<html>', '[]', '{}', '{"keys":{}}', "\xFF"].each do |text|
        stub_address(body: text)

        expect { fetch }.to raise_error(described_class::Error, /did not answer with/)
      end
    end

    it 'is refused when it takes too long' do
      stub_request(:get, uri).to_timeout

      expect { fetch }.to raise_error(described_class::Error, /could not be read/)
    end

    it 'is refused when the whole request takes too long' do
      stub_const("#{described_class}::TOTAL_TIMEOUT_SECONDS", 0.05)
      allow(Resolv).to receive(:getaddresses) { sleep 1 }

      expect { fetch }.to raise_error(described_class::Error, 'could not be read: Timeout::Error')
    end
  end

  it 'skips keys that cannot be used' do
    unusable = [
      jwk_for(rsa, use: 'enc'),
      jwk_for(rsa, alg: 'RS512'),
      jwk_for(rsa, kid: nil),
      jwk_for(rsa, kid: 'a' * 257),
      jwk_for(rsa, d: 'AQAB'),
      jwk_for(rsa, e: 'AQ'),
      jwk_for(rsa, n: 'AQAB'),
      jwk_for(rsa, n: 1),
      jwk_for(OpenSSL::PKey::RSA.new(1024)),
      { kty: 'oct', kid: 'key-1', k: 'c2VjcmV0' },
      JWT::JWK.new(OpenSSL::PKey::EC.generate('prime256v1'), 'key-1').export,
      'text',
    ]
    good = jwk_for(rsa, kid: 'good')
    stub_address(body: { keys: [*unusable, good] }.to_json)

    expect(fetch.pluck('kid')).to eq(['good'])
  end
end
