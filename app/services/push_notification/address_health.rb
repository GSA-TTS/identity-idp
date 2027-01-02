# frozen_string_literal: true

module PushNotification
  # Counts failed deliveries in a row to one partner address. After too many, the address is paused
  # for a while, so that one server that is down does not keep the job workers waiting on timeouts.
  class AddressHealth
    def initialize(url, redis_pool: REDIS_THROTTLE_POOL)
      @url = url
      @redis_pool = redis_pool
    end

    # @return [Integer] seconds left in the pause, or 0
    def paused_for
      redis_pool.with { |redis| redis.ttl(pause_key) }.clamp(0..)
    end

    def paused?
      paused_for.positive?
    end

    # The count is kept after a pause ends, so one more failure starts the next pause.
    # @return [Integer] failures in a row
    def record_failure
      failures = redis_pool.with do |redis|
        redis.multi do |multi|
          multi.incr(failures_key)
          multi.expire(failures_key, 1.day.to_i)
        end.first
      end

      if failures >= IdentityConfig.store.risc_notifications_pause_after_failures
        redis_pool.with { |redis| redis.set(pause_key, 1, ex: pause_seconds) }
      end

      failures
    end

    # The server answered, so the next failure starts a new count
    def record_answer
      redis_pool.with { |redis| redis.del(failures_key, pause_key) }
    end

    # @return [Integer] how long a whole pause lasts
    def pause_seconds
      IdentityConfig.store.risc_notifications_pause_in_minutes.minutes.to_i
    end

    private

    attr_reader :url, :redis_pool

    def failures_key
      "push-notification-failures:#{url}"
    end

    def pause_key
      "push-notification-paused:#{url}"
    end
  end
end
