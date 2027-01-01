# frozen_string_literal: true

module Accounts
  # Lets a person enter a representative's code, and remove a representative they have.
  class RepresentativesController < ApplicationController
    include RenderConditionConcern
    include RepresentativeGrantsConcern

    check_or_render_not_found -> { IdentityConfig.store.representatives_enabled }

    before_action :confirm_two_factor_authenticated
    before_action :confirm_user_is_not_suspended
    before_action :prompt_for_password_if_name_locked, only: %i[new create]
    before_action :find_grant, only: %i[show destroy]

    def new; end

    def create
      form = RepresentativeCodeForm.new(
        user: current_user, name: verified_name, code: params[:code],
      )
      result = form.submit
      analytics.representative_grant_code_entered(**result)

      if result.success?
        user_session[:representative_code] = params[:code]
        redirect_to account_representative_approval_url
      else
        @error_message = representative_error_message(result)
        render :new
      end
    end

    # Asks the person to confirm
    def show; end

    def destroy
      end_grant(@grant)
      flash[:success] = t('representatives.removed')
      redirect_to account_connected_services_url
    end

    private

    def find_grant
      @grant = current_user.grants_as_person.active.find_by(uuid: params[:id])
      redirect_to account_connected_services_url if @grant.nil?
    end
  end
end
