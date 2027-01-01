require 'rails_helper'

RSpec.describe AccountRecovery::TimeIntervals do
  describe '.wait_period_interval' do
    it 'formats the configured recovery wait period' do
      allow(IdentityConfig.store).to receive(:account_recovery_wait_period_hours).and_return(48)

      expect(described_class.wait_period_interval).to eq('48 hours')
    end
  end

  describe '.token_valid_period_interval' do
    it 'formats the configured recovery token validity window' do
      allow(IdentityConfig.store).to receive(:account_recovery_token_valid_for_hours)
        .and_return(6)

      expect(described_class.token_valid_period_interval).to eq('6 hours')
    end
  end

  describe '.replacement_mfa_window_interval' do
    it 'formats the replacement MFA window' do
      allow(IdentityConfig.store).to receive(:account_recovery_replacement_mfa_window_hours)
        .and_return(12)

      expect(described_class.replacement_mfa_window_interval).to eq('12 hours')
    end
  end
end
