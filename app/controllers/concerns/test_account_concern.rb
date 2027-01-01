# frozen_string_literal: true

module TestAccountConcern
  def current_test_account
    current_user&.test_account
  end

  def refuse_test_account(reason)
    analytics.test_account_refused(reason:, issuer: sp_session[:issuer])
    redirect_to test_account_refused_url(reason:)
  end
end
