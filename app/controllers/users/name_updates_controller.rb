# frozen_string_literal: true

module Users
  # Asks a signed-in user to confirm a name of record change an allowed agency sent (see
  # SecurityEvent.pending_name_update_for). Confirming re-encrypts the active profile with the new
  # middle and last name, as account reactivation does, and shows the new personal key. The profile
  # keeps its verified_at and idv_level: no identity verification happened.
  class NameUpdatesController < ApplicationController
    include SecureHeadersConcern

    before_action :confirm_two_factor_authenticated
    before_action :apply_secure_headers_override
    before_action :load_name_update
    before_action :confirm_pii_cached

    helper_method :new_name, :agency_name

    def show
      analytics.name_update_visited(issuer: @name_update.issuer)
    end

    def update
      mismatch = @name_update.name_update_mismatch(cached_pii)
      return discard(mismatch) if mismatch

      updated_pii = @name_update.apply_name_update(cached_pii)
      form = verify_password_form(updated_pii)
      result = Profile.transaction { form.submit.tap { |r| save_profile if r.success? } }
      analytics.name_update_submitted(**result, issuer: @name_update.issuer)

      if result.success?
        complete(updated_pii, form.personal_key)
      else
        flash.now[:error] = t('errors.messages.password_incorrect')
        render :show
      end
    end

    def skip
      user_session[:name_update_skipped] = true
      redirect_to after_sign_in_path_for(current_user)
    end

    private

    def load_name_update
      @name_update = SecurityEvent.pending_name_update_for(current_user)
      redirect_to account_url if @name_update.blank?
    end

    # Signing in without a password (PIV/CAC) leaves no decrypted PII; capture it first.
    def confirm_pii_cached
      redirect_to capture_password_url if cached_pii.blank?
    end

    def cached_pii
      @cached_pii ||= Pii::Cacher.new(current_user, user_session).fetch(profile.id)
    end

    def profile
      @profile ||= current_user.active_profile
    end

    def new_name
      @name_update.name_payload.values_at(:first_name, :middle_name, :last_name).compact.join(' ')
    end

    def agency_name
      ServiceProvider.find_by(issuer: @name_update.issuer)&.agency&.name || APP_NAME
    end

    def verify_password_form(updated_pii)
      VerifyPasswordForm.new(
        user: current_user,
        profile:,
        password: params.require(:user).permit(:password)[:password],
        decrypted_pii: updated_pii,
        decrypted_attempt_events: AttemptsApi::Cacher.new(current_user, user_session).fetch,
      )
    end

    def save_profile
      profile.proofing_components = (profile.proofing_components || {}).merge(
        'name_of_record_update' => {
          'issuer' => @name_update.issuer,
          'occurred_at' => @name_update.occurred_at.iso8601,
        },
      )
      profile.save!
      @name_update.update!(encrypted_payload: nil)
    end

    def discard(mismatch_reason)
      @name_update.update!(encrypted_payload: nil)
      analytics.name_update_submitted(success: false, issuer: @name_update.issuer, mismatch_reason:)
      flash[:error] = t('users.name_update.mismatch')
      redirect_to after_sign_in_path_for(current_user)
    end

    def complete(updated_pii, personal_key)
      Pii::Cacher.new(current_user, user_session).save_decrypted_pii(updated_pii, profile.id)
      UserAlerts::AlertUserAboutNameUpdate.call(current_user)
      user_session.delete(:name_update_skipped)
      user_session[:personal_key] = personal_key
      user_session[:name_update_applied] = true
      redirect_to manage_personal_key_url
    end
  end
end
