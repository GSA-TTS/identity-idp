require 'rails_helper'

RSpec.describe IdentityConfig do
  let(:default_yaml_config) do
    YAML.safe_load_file(Rails.root.join('config', 'application.yml.default')).freeze
  end

  describe '.key_types' do
    subject(:key_types) { Identity::Hostdata.config_builder.key_types }

    it 'has defaults defined for all keys in default configuration' do
      aggregate_failures do
        key_types.keys.each do |key|
          expect(default_yaml_config)
            .to have_key(key.to_s), "expected default configuration to include value for #{key}"
        end
      end
    end

    it 'has all _enabled keys as booleans' do
      aggregate_failures do
        key_types.select { |key, _type| key.to_s.end_with?('_enabled') }
          .each do |key, type|
            expect(type).to eq(:boolean), "expected #{key} to be a boolean"
          end
      end
    end

    it 'has all _at keys as timestamps' do
      aggregate_failures do
        key_types.select { |key, _type| key.to_s.end_with?('_at') }
          .each do |key, type|
            expect(type).to eq(:timestamp), "expected #{key} to be a timestamp"
          end
      end
    end

    it 'has all _timeout keys as numbers' do
      aggregate_failures do
        key_types.select { |key, _type| key.to_s.end_with?('_timeout') }
          .each do |key, type|
            expect(type).to eq(:float).or(eq(:integer)), "expected #{key} to be a number"
          end
      end
    end
  end

  describe 'LIVE_SETTINGS' do
    it 'only lists settings that exist' do
      expect(IdentityConfig::LIVE_SETTINGS - Identity::Hostdata.config_builder.key_types.keys)
        .to be_empty
    end

    it 'does not list settings that are only read at startup' do
      startup_files = Rails.root.glob('config/{*.rb,database.yml,environments/*,initializers/*}')
      read_at_startup = startup_files.flat_map do |file|
        file.read.scan(/(?:IdentityConfig\.store|Identity::Hostdata\.config)\.(\w+)/).flatten
      end

      expect(read_at_startup).to include('enable_test_routes')
      expect(IdentityConfig::LIVE_SETTINGS & read_at_startup.map(&:to_sym)).to be_empty
    end

    it 'does not list settings that app/ and lib/ keep from when they load' do
      read_at_load = Rails.root.glob('{app,lib}/**/*.rb').flat_map do |file|
        settings_read_at_load(Prism.parse_file(file.to_s).value)
      end

      expect(read_at_load).to include(:doc_auth_max_attempts, :otp_valid_for, :email_from)
      expect(IdentityConfig::LIVE_SETTINGS & read_at_load).to be_empty
    end

    it 'lists all of the percentages of an A/B test or none of them' do
      expect(settings_read_by_buckets(AbTests::DOC_AUTH_VENDOR)).to include(
        :doc_auth_vendor_switching_enabled,
        :doc_auth_vendor_socure_percent,
        :doc_auth_vendor_lexis_nexis_percent,
      )

      AbTests.all.each_pair do |name, ab_test|
        settings = settings_read_by_buckets(ab_test)
        live = settings & IdentityConfig::LIVE_SETTINGS
        expect(live).to be_empty.or(match_array(settings)),
                        "#{name} has live settings #{live}, but not #{settings - live}"
      end
    end

    # The settings that the percentages of an A/B test are read from
    def settings_read_by_buckets(ab_test)
      buckets = ab_test.instance_variable_get(:@buckets)
      return [] if !buckets.is_a?(Proc)

      read = []
      config = Object.new
      config.define_singleton_method(:method_missing) do |name|
        read << name
        # Turns switches on, so that the percentages behind them are read too
        IdentityConfig.store.public_send(name).then { |value| value == false || value }
      end
      buckets.call(config)
      read.uniq
    end

    # Reads in constants and class bodies, and in the methods of the same file that they call,
    # such as RateLimiter::CACHED_RATE_LIMIT_CONFIG. Reads in other methods and in lambdas are live.
    def settings_read_at_load(tree)
      methods = nodes_run_at_load(tree, skip_methods: false).grep(Prism::DefNode).group_by(&:name)
      constants = nodes_run_at_load(tree).select do |node|
        node.is_a?(Prism::ConstantWriteNode) || node.is_a?(Prism::ConstantPathWriteNode)
      end
      code = nodes_run_at_load(tree, skip_blocks: true) +
             constants.flat_map { |constant| [constant.value, *nodes_run_at_load(constant.value)] }
      code.each do |node| # Also goes through the nodes that this adds
        next if !node.is_a?(Prism::CallNode) || ![nil, :self_node].include?(node.receiver&.type)
        methods.delete(node.name)&.each do |method|
          code.concat(nodes_run_at_load(method.body)) if method.body
        end
      end
      code.filter_map do |node|
        next if !node.is_a?(Prism::CallNode) || !node.receiver.is_a?(Prism::CallNode)
        receiver = node.receiver.slice.delete_prefix('::')
        node.name if ['IdentityConfig.store', 'Identity::Hostdata.config'].include?(receiver)
      end
    end

    def nodes_run_at_load(node, skip_methods: true, skip_blocks: false)
      node.compact_child_nodes.flat_map do |child|
        next [] if skip_methods && (child.is_a?(Prism::DefNode) || child.is_a?(Prism::LambdaNode))
        next [] if skip_blocks && child.is_a?(Prism::BlockNode)
        [child, *nodes_run_at_load(child, skip_methods:, skip_blocks:)]
      end
    end
  end

  describe 'idv_contact_phone_number' do
    it 'has config value for contact phone number' do
      contact_number = Identity::Hostdata.config.idv_contact_phone_number

      expect(contact_number).to_not be_empty
      expect(contact_number).to match(/\(\d{3}\)\ \d{3}-\d{4}/)
    end
  end

  describe 'in_person_outage_message_enabled' do
    it 'has valid config values for dates when outage enabled' do
      if Identity::Hostdata.config.in_person_outage_message_enabled
        expect(Identity::Hostdata.config.in_person_outage_expected_update_date).to_not be_empty
        expect(Identity::Hostdata.config.in_person_outage_emailed_by_date).to_not be_empty

        update_date = Identity::Hostdata.config.in_person_outage_expected_update_date.to_date
        update_month, update_day, update_year =
          Identity::Hostdata.config.in_person_outage_expected_update_date.remove(',').split(' ')

        expect(Date::MONTHNAMES.include?(update_month && update_month.capitalize)).to be_truthy
        expect(update_day).to_not be_empty
        expect(update_year).to_not be_empty
        expect { update_date }.to_not raise_error

        email_date = Identity::Hostdata.config.in_person_outage_emailed_by_date.to_date
        email_month, email_day, email_year =
          Identity::Hostdata.config.in_person_outage_emailed_by_date.remove(',').split(' ')

        expect(Date::MONTHNAMES.include?(email_month && email_month.capitalize)).to be_truthy
        expect(email_day).to_not be_empty
        expect(email_year).to_not be_empty
        expect { email_date }.to_not raise_error
      end
    end
  end

  describe '.unused_keys' do
    it 'does not have any unused keys' do
      expect(Identity::Hostdata.config_builder.unused_keys).to be_empty
    end
  end

  describe 'redundant configuration' do
    it 'does not use the default value in development' do
      check_for_default('development')
    end

    it 'does not use the default value in production' do
      check_for_default('production')
    end

    it 'does not use the default value in test' do
      check_for_default('test')
    end

    it 'does not define an identical value in development, production, and test' do
      keys = Identity::Hostdata.config_builder.key_types.map { |key, _type| key.to_s }
      aggregate_failures do
        keys.each do |key|
          expect(
            !default_yaml_config.key?(key) &&
              default_yaml_config['production'].key?(key) &&
              default_yaml_config['production'][key] == default_yaml_config['test'][key] &&
              default_yaml_config['test'][key] == default_yaml_config['development'][key],
          ).to(
            eq(false),
            "#{key} uses the same value in development, production and test instead of a default",
          )
        end
      end
    end
  end

  def check_for_default(env_name)
    aggregate_failures do
      default_yaml_config[env_name].each do |key, value|
        next unless default_yaml_config.key?(key)
        expect(value).to_not(
          eq(default_yaml_config[key]),
          "#{key} in #{env_name} uses the default value",
        )
      end
    end
  end
end
