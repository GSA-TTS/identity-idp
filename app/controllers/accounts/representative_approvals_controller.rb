# frozen_string_literal: true

module Accounts
  # Shows a person who asks to act for them and for what, and lets them approve it.
  class RepresentativeApprovalsController < ApplicationController
    include RenderConditionConcern
    include ReauthenticationRequiredConcern
    include RepresentativeGrantsConcern

    # The choices for how many days it lasts
    DAYS = [30, 90, 365].freeze

    check_or_render_not_found -> { IdentityConfig.store.representatives_enabled }

    before_action :confirm_two_factor_authenticated
    before_action :confirm_user_is_not_suspended
    before_action :prompt_for_password_if_name_locked
    # Approving opens the person's records to someone else.
    before_action :confirm_recently_authenticated_2fa
    before_action :find_request

    def new; end

    def create
      form = RepresentativeApprovalForm.new(
        user: current_user,
        name: verified_name,
        code:,
        scopes: params.permit(scopes: {})[:scopes].to_h.keys,
        days: params[:days].to_i,
      )
      result = form.submit
      analytics.representative_grant_approved(**result)

      if result.success?
        user_session.delete(:representative_code)
        notify_of_representative(form.grant)
        flash[:success] = t('representatives.added')
        redirect_to account_connected_services_url
      else
        @error_message = representative_error_message(result)
        render :new
      end
    end

    private

    def find_request
      form = RepresentativeCodeForm.new(user: current_user, name: verified_name, code:)
      if code.present? && form.submit.success?
        @grant = form.grant
      else
        redirect_to new_account_representative_url
      end
    end

    def code
      user_session[:representative_code]
    end
  end
end
