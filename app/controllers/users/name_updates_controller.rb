# frozen_string_literal: true

module Users
  # Asks a signed-in user to confirm a name of record change an allowed agency sent
  # (PendingNameUpdate). Confirming re-encrypts the profile with their password and shows the new
  # personal key; skipping defers it to the next sign-in; declining discards it.
  class NameUpdatesController < ApplicationController
    include SecureHeadersConcern

    before_action :confirm_two_factor_authenticated
    before_action :apply_secure_headers_override
    before_action :load_pending_update

    def show
      analytics.name_update_visited(issuer: @pending_update.issuer)
      @new_name = new_name
      @agency_name = agency_name
    end

    def update
      form = NameUpdateConfirmationForm.new(
        user: current_user,
        password: params.require(:user).permit(:password)[:password],
        pending_update: @pending_update,
        user_session:,
      )
      result = form.submit
      analytics.name_update_submitted(**result)

      if result.success?
        handle_success(form.personal_key)
      elsif form.mismatch?
        flash[:error] = t('users.name_update.mismatch')
        redirect_to after_sign_in_path_for(current_user)
      else
        flash.now[:error] = t('errors.messages.password_incorrect')
        @new_name = new_name
        @agency_name = agency_name
        render :show
      end
    end

    def skip
      analytics.name_update_skipped(issuer: @pending_update.issuer)
      user_session[:name_update_skipped] = true
      redirect_to after_sign_in_path_for(current_user)
    end

    def destroy
      analytics.name_update_declined(issuer: @pending_update.issuer)
      @pending_update.destroy!
      redirect_to after_sign_in_path_for(current_user)
    end

    private

    def load_pending_update
      @pending_update = PendingNameUpdate.actionable_for(current_user)
      redirect_to account_url if @pending_update.blank?
    end

    def handle_success(personal_key)
      UserAlerts::AlertUserAboutNameUpdate.call(current_user)
      user_session.delete(:name_update_skipped)
      user_session[:personal_key] = personal_key
      user_session[:name_update_applied] = true
      redirect_to manage_personal_key_url
    end

    def new_name
      @pending_update.payload.values_at(:first_name, :middle_name, :last_name).compact.join(' ')
    end

    def agency_name
      ServiceProvider.find_by(issuer: @pending_update.issuer)&.agency&.name || APP_NAME
    end
  end
end
