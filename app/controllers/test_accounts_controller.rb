# frozen_string_literal: true

# What a test account sees in place of identity verification and the consent screen.
class TestAccountsController < ApplicationController
  include TestAccountConcern
  include SecureHeadersConcern

  before_action :confirm_two_factor_authenticated
  before_action :confirm_test_account
  before_action :confirm_permitted, only: [:show, :update]
  before_action :apply_secure_headers_override, only: [:show]

  def show
    analytics.test_account_share_visited(issuer: current_sp.issuer)
    @presenter = TestAccountSharePresenter.new(
      test_account: current_test_account,
      service_provider: current_sp,
      requested_attributes: decorated_sp_session.requested_attributes,
      email: sp_email,
    )
  end

  def update
    user_session[:test_account_share_request_id] = sp_session[:request_id]
    redirect_to sp_session_request_url_with_updated_params, allow_other_host: true
  end

  def refused
    @reason = params[:reason].to_s
    @sp_name = decorated_sp_session.sp_name
  end

  private

  def confirm_test_account
    redirect_to account_url unless current_test_account
  end

  def confirm_permitted
    return redirect_to account_url if sp_session[:request_url].blank?

    reason = current_test_account.refusal_reason(current_sp)
    refuse_test_account(reason) if reason
  end

  def sp_email
    current_user.last_sign_in_email_address.email
  end
end
