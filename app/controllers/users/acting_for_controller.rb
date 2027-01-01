# frozen_string_literal: true

module Users
  # Asks someone who can act for others at a service who they are signing in for.
  class ActingForController < ApplicationController
    include SecureHeadersConcern
    include ActingForConcern

    before_action :confirm_two_factor_authenticated
    before_action :confirm_choice
    before_action :apply_secure_headers_override, only: :new

    def new
      @grants = acting_for_grants
    end

    # The sign-in goes on, and comes back here if the choice is not a valid one.
    def create
      sp_session[:acting_for] = params[:acting_for].to_s
      redirect_to sp_session_request_url_with_updated_params, allow_other_host: true
    end

    private

    def confirm_choice
      if sp_session[:request_url].blank?
        redirect_to account_url
      elsif acting_for_grants.empty?
        redirect_to sp_session_request_url_with_updated_params, allow_other_host: true
      end
    end
  end
end
