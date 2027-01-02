# frozen_string_literal: true

require 'ssrf_filter'

module OpenidConnect
  # Reads the public keys that a partner's app publishes at its `jwks_uri` (RFC 7517 §5).
  #
  # The address comes from outside Login.gov, so the request is kept narrow: HTTPS on the usual
  # port, on a host the app already uses, no redirects, no private network addresses, and limits
  # on time and size. `SsrfFilter` connects to the same IP address that it checked, so a DNS answer
  # that changes in between cannot point the request somewhere else.
  class ClientJwksFetcher
    OPEN_TIMEOUT_SECONDS = 2
    READ_TIMEOUT_SECONDS = 2
    TOTAL_TIMEOUT_SECONDS = 4
    MAX_BYTES = 64.kilobytes.freeze
    MAX_KID_LENGTH = 256
    KEY_BITS = (2048..4096)
    KEY_EXPONENTS = (65_537..(2 ** 32))

    class Error < StandardError; end

    # @param uri [String]
    # @param allowed_hosts [Array<String>]
    def initialize(uri:, allowed_hosts:)
      @uri = uri
      @allowed_hosts = allowed_hosts
    end

    # @return [Array<Hash>] the usable keys, each with only `kty`, `kid`, `n` and `e`
    # @raise [Error] when the address is not allowed, or did not answer with a set of keys
    def fetch
      validate_uri
      parse_keys(response_body)
    end

    private

    attr_reader :uri, :allowed_hosts

    def validate_uri
      parsed = URI.parse(uri)
      raise Error, 'address must use https on port 443' unless
        parsed.is_a?(URI::HTTPS) && parsed.port == URI::HTTPS::DEFAULT_PORT
      raise Error, 'address must not have a username or password' if parsed.userinfo
      raise Error, 'address must be on a host of a redirect URI' unless
        allowed_hosts.include?(parsed.host&.downcase)
    rescue URI::InvalidURIError
      raise Error, 'address is not a URL'
    end

    # The timeouts of Net::HTTP are for each read, so a server that sends one byte at a time needs
    # a limit on the whole request.
    def response_body
      body = +''
      response = Timeout.timeout(TOTAL_TIMEOUT_SECONDS) do
        SsrfFilter.get(uri, **request_options) do |streamed|
          read_limited(streamed, body) if streamed.is_a?(Net::HTTPOK)
        end
      end
      raise Error, "answered with status #{response.code}" unless response.is_a?(Net::HTTPOK)

      body
    rescue SsrfFilter::Error, Timeout::Error, SystemCallError, SocketError, IOError,
           Resolv::ResolvError, OpenSSL::SSL::SSLError, Net::ProtocolError,
           Net::HTTPBadResponse => e
      raise Error, "could not be read: #{e.class}"
    end

    def request_options
      {
        scheme_whitelist: %w[https],
        max_redirects: 0,
        # Without compression, the size that is counted is the size that was sent.
        headers: { 'Accept' => 'application/json', 'Accept-Encoding' => 'identity' },
        http_options: {
          open_timeout: OPEN_TIMEOUT_SECONDS,
          ssl_timeout: OPEN_TIMEOUT_SECONDS,
          read_timeout: READ_TIMEOUT_SECONDS,
          max_retries: 0,
        },
      }
    end

    def read_limited(response, body)
      response.read_body do |chunk|
        body << chunk
        raise Error, "is larger than #{MAX_BYTES} bytes" if body.bytesize > MAX_BYTES
      end
    end

    def parse_keys(body)
      keys = JSON.parse(body).then { |json| json['keys'] if json.is_a?(Hash) }
      raise Error, 'did not answer with a set of keys' unless keys.is_a?(Array)

      keys.select { |key| usable?(key) }.map { |key| key.slice('kty', 'kid', 'n', 'e') }
    rescue JSON::ParserError, EncodingError
      raise Error, 'did not answer with JSON'
    end

    # A set may hold keys for other uses, so a key that can't be used is skipped.
    def usable?(key)
      key.is_a?(Hash) &&
        key['kty'] == 'RSA' &&
        key['kid'].is_a?(String) && key['kid'].length.between?(1, MAX_KID_LENGTH) &&
        [nil, 'sig'].include?(key['use']) &&
        [nil, 'RS256'].include?(key['alg']) &&
        !key.key?('d') && # a private key that was published is no longer a secret
        strong?(key)
    end

    def strong?(key)
      public_key = JWT::JWK.new(key.slice('kty', 'n', 'e')).public_key
      KEY_BITS.cover?(public_key.n.num_bits) &&
        KEY_EXPONENTS.cover?(public_key.e.to_i) && public_key.e.odd?
    rescue JWT::JWKError, OpenSSL::OpenSSLError, ArgumentError, TypeError, NoMethodError
      false
    end
  end
end
