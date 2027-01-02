# frozen_string_literal: true

module AttemptsApi
  class RedisClient
    # What follows the issuer in a key: the UTC hour the events in it occurred in.
    HOUR_FORMAT = /\A\d{4}-\d{2}-\d{2}T\d{2}:00:00Z\z/

    attr_reader :redis_pool
    def initialize
      @redis_pool = REDIS_ATTEMPTS_API_POOL
    end

    def write_event(event_key:, jwe:, timestamp:, issuer:)
      key = key(timestamp, issuer)
      @redis_pool.with do |client|
        client.hset(key, event_key, jwe)
        client.expire(key, event_ttl_seconds)
      end
    end

    def read_events(issuer:, batch_size: 1000)
      events = {}
      hourly_keys(issuer).each do |hourly_key|
        @redis_pool.with do |client|
          client.hscan_each(hourly_key, count: batch_size) do |k, v|
            break if events.keys.count == batch_size

            events[k] = v
          end
        end
      end
      events
    end

    def delete_events(issuer:, keys:)
      total_deleted = 0
      hourly_keys(issuer).each do |hourly_key|
        @redis_pool.with do |client|
          total_deleted += client.hdel(hourly_key, keys)
        end
      end

      total_deleted
    end

    private

    def event_ttl_seconds
      IdentityConfig.store.attempts_api_event_ttl_seconds
    end

    # KEYS matches a glob, so the issuer is escaped, and keys of other issuers that begin with this
    # issuer and a colon are left out by checking that only an hour follows the prefix.
    def hourly_keys(issuer)
      prefix = key_prefix(issuer)
      @redis_pool.with do |client|
        client.keys("#{prefix.gsub(/[*?\[\]\\]/) { |c| "\\#{c}" }}*")
      end.select { |key| key.delete_prefix(prefix).match?(HOUR_FORMAT) }.sort
    end

    def key(timestamp, issuer)
      formatted_time = timestamp.in_time_zone('UTC').change(min: 0, sec: 0).iso8601
      "#{key_prefix(issuer)}#{formatted_time}"
    end

    def key_prefix(issuer)
      "attempts-api-events:#{issuer}:"
    end
  end
end
