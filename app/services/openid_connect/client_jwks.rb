# frozen_string_literal: true

module OpenidConnect
  # Finds the public key that a partner's app signed with, among the keys at its `jwks_uri`. Keeps a
  # copy of the keys, so most requests don't wait for the partner's server and a short outage there
  # doesn't stop people from signing in.
  class ClientJwks
    # How old the copy can be before it is read again. A key that the partner removes can be used
    # for this long.
    REFRESH_AFTER = 1.hour.freeze
    # How long the last good copy is used when the address can't be read.
    KEEP_FOR = 1.day.freeze
    # Every attempt counts, so that made-up key IDs can't send many requests to a partner.
    MAX_FETCHES_PER_MINUTE = 5

    def initialize(service_provider)
      @service_provider = service_provider
    end

    # @param kid [String, nil] the key ID in the header of the token
    # @return [OpenSSL::PKey::RSA, nil]
    def public_key(kid)
      return unless service_provider.jwks_uri_allowed?
      return unless kid.is_a?(String) && kid.length.between?(1, ClientJwksFetcher::MAX_KID_LENGTH)

      copy = read_copy
      if copy.nil? || expired?(copy) || find_key(copy, kid).nil?
        copy = fetch_within_limit || copy
      end

      jwk = copy && find_key(copy, kid)
      JWT::JWK.new(jwk).public_key if jwk
    end

    private

    attr_reader :service_provider

    def find_key(copy, kid)
      copy['keys'].find { |key| key['kid'] == kid }
    end

    def expired?(copy)
      copy['fetched_at'] <= REFRESH_AFTER.ago.to_i
    end

    def fetch_within_limit
      limiter.attempt! { fetch }
    rescue RedisRateLimiter::LimitError
      nil
    end

    def fetch
      keys = ClientJwksFetcher.new(
        uri: service_provider.jwks_uri,
        allowed_hosts: service_provider.redirect_uri_hosts,
      ).fetch
      log(success: true, key_count: keys.length)

      { 'fetched_at' => Time.zone.now.to_i, 'keys' => keys }.tap { |copy| write_copy(copy) }
    rescue ClientJwksFetcher::Error => e
      log(success: false, error: e.message)
      nil
    end

    def limiter
      RedisRateLimiter.new(
        key: "client-jwks:#{service_provider.issuer}",
        max_requests: MAX_FETCHES_PER_MINUTE,
        interval: 1.minute,
      )
    end

    def read_copy
      json = REDIS_POOL.with { |client| client.get(copy_key) }
      JSON.parse(json) if json
    end

    def write_copy(copy)
      REDIS_POOL.with { |client| client.set(copy_key, copy.to_json, ex: KEEP_FOR.to_i) }
    end

    # Includes the address, so that a new address never uses the keys of the old one.
    def copy_key
      source = "#{service_provider.issuer}\n#{service_provider.jwks_uri}"
      "client-jwks:#{Digest::SHA256.hexdigest(source)}"
    end

    def log(**result)
      Rails.logger.info(
        { event: 'client_jwks_fetch', issuer: service_provider.issuer, **result }.to_json,
      )
    end
  end
end
