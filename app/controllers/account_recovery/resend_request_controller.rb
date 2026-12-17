# frozen_string_literal: true

module AccountRecovery
  class ResendRequestController < ApplicationController
    def create
      result = AccountRecovery::ResendRequestNotice.new(signed_id: resend_params[:signed_id]).call

      if result.success?
        flash[:success] = t('account_recovery.confirm_request.resend_success')
      else
        flash[:error] = t('account_recovery.confirm_request.resend_error')
      end

      recovery_request = result.account_recovery_request
      email_address = recovery_request&.user&.last_sign_in_email_address
      if email_address.present?
        flash[:email] = email_address.email
        if recovery_request.state == AccountRecoveryRequest::WAITING
          flash[:account_recovery_resend_token] =
            AccountRecovery::ResendRequestNotice.signed_id_for(recovery_request)
        end
        redirect_to account_recovery_confirm_request_url
      else
        redirect_to root_url
      end
    end

    private

    def resend_params
      params.require(:account_recovery).permit(:signed_id)
    end
  end
end
