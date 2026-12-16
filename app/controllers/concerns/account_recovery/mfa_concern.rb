# frozen_string_literal: true

module AccountRecovery
  module MfaConcern
    extend ActiveSupport::Concern

    include AccountRecovery::RequestConcern

    private

    def complete_account_recovery_after_enrollment(auth_method:)
      return unless replacement_mfa_pending?

      recovery_request = current_account_recovery_request
      service = AccountRecovery::CompleteReplacementMfa.new(
        account_recovery_request: recovery_request,
      )
      completed = service.call
      raise ActiveRecord::RecordInvalid.new(recovery_request) unless completed

      removed_mfa_method_counts = service.removed_mfa_method_counts
      record_recovery_mfa_removal_events(removed_mfa_method_counts:)

      analytics.account_recovery_completed(
        auth_method:,
        removed_mfa_method_counts:,
        enabled_mfa_methods_count: mfa_context.enabled_mfa_methods_count,
        mfa_method_counts: mfa_context.enabled_two_factor_configuration_counts_hash,
        pii_like_keypaths: [
          [:mfa_method_counts, :phone],
          [:removed_mfa_method_counts, :phone],
        ],
      )

      sign_in(:user, current_user, force: true)
      user_session.delete(:account_recovery_request_id)
      user_session[:account_recovery_completed] = true
    end

    def record_recovery_mfa_removal_events(removed_mfa_method_counts:)
      removed_mfa_method_counts.each_key do |friendly_name|
        event_type = AccountRecoverySuspendable::REMOVAL_EVENT_TYPES[friendly_name]
        create_user_event(event_type) if event_type
      end
    end

    def cancel_account_recovery_request_for_mfa_use(auth_method:)
      return unless UserSessionContext.authentication_context?(context)

      cancellation = AccountRecovery::CancelRequest.new(
        user: current_user,
        reason: AccountRecoveryRequest::CANCEL_REASON_MFA_USED,
      )
      return unless cancellation.call

      analytics.account_recovery_cancelled(
        reason: AccountRecoveryRequest::CANCEL_REASON_MFA_USED,
        recovery_state: cancellation.recovery_state,
        mfa_method: auth_method,
      )
      flash[:success] = t('account_recovery.pending.cancel_success_html', app_name: APP_NAME)
    end

    def next_account_recovery_setup_path
      return confirmation_path if next_setup_choice

      user_session.delete(:account_recovery_completed)
      user_session.delete(:mfa_selections)
      user_session.delete(:next_mfa_selection_choice)
      flash[:success] = t('account_recovery.new_mfa_setup.completed_html')
      after_sign_in_path_for(current_user)
    end
  end
end
