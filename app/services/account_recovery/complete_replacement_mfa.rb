# frozen_string_literal: true

module AccountRecovery
  class CompleteReplacementMfa
    attr_reader :removed_mfa_method_counts

    def initialize(account_recovery_request:)
      @account_recovery_request = account_recovery_request
      @removed_mfa_method_counts = {}
    end

    # @return [Boolean] whether the request was completed
    def call
      completed = complete_request
      notify_user if completed
      completed
    end

    private

    attr_reader :account_recovery_request

    def complete_request
      account_recovery_request.with_lock do
        return false unless account_recovery_request.replacement_mfa_pending?

        removed_counts = destroy_suspended_configurations

        completed = account_recovery_request.transition_to!(AccountRecoveryRequest::COMPLETED)
        @removed_mfa_method_counts = removed_counts if completed
        completed
      end
    end

    def notify_user
      removed_mfa_methods = removed_mfa_method_counts.keys.map(&:to_s).sort

      user.confirmed_email_addresses.each do |email_address|
        UserMailer.with(user:, email_address:)
          .account_recovery_completed(removed_mfa_methods:).deliver_now_or_later
      end
    end

    # @return [Hash{Symbol=>Integer}]
    def destroy_suspended_configurations
      counts = {}

      SuspendExistingMfa.configuration_associations(user).each do |association|
        association.where(account_recovery_request_id: account_recovery_request.id)
          .find_each do |configuration|
            friendly_name = configuration.friendly_name
            configuration.destroy!
            counts[friendly_name] = counts.fetch(friendly_name, 0) + 1
          end
      end

      counts
    end

    def user
      account_recovery_request.user
    end
  end
end
