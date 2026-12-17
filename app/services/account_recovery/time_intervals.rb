# frozen_string_literal: true

module AccountRecovery
  class TimeIntervals
    def self.wait_period_interval
      WaitPeriodFormatter.call(IdentityConfig.store.account_recovery_wait_period_hours.hours)
    end

    def self.token_valid_period_interval
      WaitPeriodFormatter.call(IdentityConfig.store.account_recovery_token_valid_for_hours.hours)
    end

    def self.replacement_mfa_window_interval
      WaitPeriodFormatter.call(AccountRecoveryRequest.replacement_mfa_window)
    end
  end
end
