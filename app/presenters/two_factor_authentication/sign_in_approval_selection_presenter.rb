# frozen_string_literal: true

module TwoFactorAuthentication
  class SignInApprovalSelectionPresenter < SignInSelectionPresenter
    def type
      :sign_in_approval
    end

    def label
      t('two_factor_authentication.sign_in_approval.heading')
    end

    def info
      t('two_factor_authentication.sign_in_approval.option_info', app_name: APP_NAME)
    end
  end
end
