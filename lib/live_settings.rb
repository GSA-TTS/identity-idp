# frozen_string_literal: true

require 'identity/hostdata'

# Lets the settings in IdentityConfig::LIVE_SETTINGS change while the app runs, without a recycle.
#
# A background thread in each process re-reads application.yml and replaces those settings in
# memory, so requests only ever read memory. If the file can't be read or one of the values is
# invalid, all of the current values stay.
class LiveSettings
  # Applies the same types and checks as at startup, but only to the live settings
  class Builder < Identity::Hostdata::ConfigBuilder
    def add(key, **)
      super if IdentityConfig::LIVE_SETTINGS.include?(key)
    end
  end

  # Names the A/B test whose percentages can't be used, because the log only shows the error class
  class AbTestError < RuntimeError
    attr_reader :ab_test

    def initialize(ab_test, error)
      @ab_test = ab_test
      super("#{ab_test}: #{error.message}")
    end
  end

  @mutex = Mutex.new

  class << self
    # @return [RedactedStruct, nil] All settings with the latest values, or nil if none has changed
    attr_reader :config

    # Starts the thread if this process does not have one. Every read of a setting calls this,
    # because threads do not survive a fork and Puma forks its workers after the app has loaded.
    def start
      return if IdentityConfig::LIVE_SETTINGS.empty? || @thread&.alive?
      return if !interval.positive? || !Rails.application&.initialized? || !@mutex.try_lock

      begin
        @thread = new_thread if !@thread&.alive?
      ensure
        @mutex.unlock
      end
    end

    # Reads the file once. Errors are reported instead of raised, so that the thread keeps going.
    def refresh
      reader = Identity::Hostdata::ConfigReader.new(app_root: Rails.root, logger: nil, s3_client:)
      values = reader.read_configuration(Rails.env)
      latest = Builder.new.build!(values, &IdentityConfig::BUILDER).to_h
      current = config || Identity::Hostdata.config
      changed = latest.keys.reject { |key| latest[key] == current[key] }
      return if changed.empty?

      updated = current.dup
      latest.each { |key, value| updated[key] = value }
      # A new server would not start with these percentages either
      AbTests.all.each_pair do |name, ab_test|
        ab_test.validate_buckets(updated)
      rescue RuntimeError => error
        raise AbTestError.new(name, error)
      end
      @config = updated # In one step, so that nothing sees only some of the changes

      version = reader.configuration_version.dig(:app_override, :version)
      Rails.logger.info({ name: 'live_settings_changed', keys: changed, version: }.to_json)
    rescue StandardError => error
      Rails.logger.error(
        { name: 'live_settings_failed', error: error.class.name, ab_test: error.try(:ab_test) }
          .compact.to_json,
      )
      NewRelic::Agent.notice_error(error)
    end

    private

    def interval
      Identity::Hostdata.config.live_settings_refresh_interval_in_seconds
    end

    def new_thread
      thread = Thread.new do
        sleep(rand * interval) # Processes start at the same time, so spread out their reads
        loop do
          refresh
          sleep(interval)
        end
      end
      thread.name = 'live_settings'
      # Without this, Puma warns about a thread from before the fork. Each worker starts its own.
      thread.thread_variable_set(:fork_safe, true)
      thread
    end

    # Reused, so that AWS credentials are not fetched for every read. It does not log, because that
    # would add a line to the log for every read.
    def s3_client
      return if !Identity::Hostdata.in_datacenter? || ENV['LOGIN_SKIP_REMOTE_CONFIG']
      @s3_client ||= Aws::S3::Client.new(region: Identity::Hostdata.aws_region, logger: nil)
    end
  end
end
