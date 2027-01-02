# frozen_string_literal: true

module SignUp
  class EmailConfirmationsController < ApplicationController
    include UnconfirmedUserConcern
    include AuthorizationCountConcern

    before_action :find_user_with_confirmation_token
    before_action :confirm_user_needs_sign_up_confirmation
    before_action :remember_email_address_for_ab_test
    before_action :log_validator_result
    before_action :stop_if_invalid_token
    before_action :store_sp_metadata_in_session, only: [:create]

    def create
      process_successful_confirmation(@confirmation_token)
    rescue ActiveRecord::RecordNotUnique
      process_already_confirmed_user
    end

    private

    # Kept apart from sign_up_email_fingerprint, which is only for browsers that asked for the email
    def remember_email_address_for_ab_test
      session[:sign_up_link_email_fingerprint] = @email_address&.email_fingerprint
    end

    def log_validator_result
      log_email_confirmation(confirmation_method: :link, same_browser: same_browser?)
    end

    # Whether this browser asked for the email. The session shows that for as long as it lasts. The
    # device cookie shows it for longer, but only for the browser that first used the address.
    # @return [Boolean,nil]
    def same_browser?
      return if @email_address.blank?
      return true if session[:sign_up_email_fingerprint] == @email_address.email_fingerprint
      cookies[:device].present? && @user.devices.exists?(cookie_uuid: cookies[:device])
    end

    def store_sp_metadata_in_session
      return if request_id.blank?
      StoreSpMetadataInSession.new(session:, request_id:).call
      bump_auth_count
    end

    def request_id
      params[:_request_id]
    end
  end
end
