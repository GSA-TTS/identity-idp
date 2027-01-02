require 'rails_helper'

RSpec.describe Telephony::PinpointConfiguration do
  context '#add_sms_config' do
    it 'defaults to Pinpoint' do
      config = described_class.new
      sms = config.add_sms_config { |_sms| }
      expect(sms.api).to eq('pinpoint')
    end

    it 'does not enable EUM just because a configuration set is present' do
      config = described_class.new
      sms = config.add_sms_config { |entry| entry.configuration_set_name = 'identitysandbox-gov' }
      expect(sms.api).to eq('pinpoint')
    end

    it 'rejects unknown APIs' do
      expect do
        described_class.new.add_sms_config { |sms| sms.api = 'unknown' }
      end.to raise_error('invalid SMS API')
    end

    [nil, '', 'invalid name', 'x' * 257].each do |name|
      it "rejects an invalid EUM configuration set: #{name.inspect}" do
        expect do
          described_class.new.add_sms_config do |sms|
            sms.api = 'eum'
            sms.configuration_set_name = name
          end
        end.to raise_error('EUM SMS requires a valid configuration set name')
      end
    end

    it 'accepts explicit EUM mode with a configuration set' do
      sms = described_class.new.add_sms_config do |entry|
        entry.api = 'eum'
        entry.configuration_set_name = 'identitysandbox-gov'
      end
      expect(sms.api).to eq('eum')
    end

    it 'raises if the same country code is used in both longcode and shortcode configuration' do
      config = Telephony::PinpointConfiguration.new
      expect do
        config.add_sms_config do |sms|
          sms.country_code_shortcodes = { 'PR' => '123456' }
          sms.country_code_longcode_pool = { 'PR' => ['+1 (939) 456-7890'] }
        end.to raise_error(
          'cannot configure a country code for both longcodes and a shortcode',
        )
      end
    end
  end
end
