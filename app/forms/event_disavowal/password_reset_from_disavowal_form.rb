# frozen_string_literal: true

module EventDisavowal
  class PasswordResetFromDisavowalForm
    include ActiveModel::Model
    include FormPasswordValidator

    attr_reader :event, :user

    def initialize(event)
      @event = event
      @user = event.user
    end

    def submit(params)
      self.password = params[:password]
      self.password_confirmation = params[:password_confirmation]
      self.validate_confirmation = params.key?(:password_confirmation)

      success = valid?
      handle_valid_password if success
      FormResponse.new(success: success, errors: errors, extra: extra_analytics_attributes)
    end

    private

    def handle_valid_password
      update_user
      mark_profiles_as_password_reset
    end

    def update_user
      ActiveRecord::Base.transaction do
        user.update!(password: password)
        user.site_key&.forget_password!
        UnlockKey.forget_for!(user)
      end
    end

    # A profile waiting on an in-person result is encrypted with the old password too. Without this
    # reason, the next sign-in fails to decrypt it and cancels the enrollment.
    def mark_profiles_as_password_reset
      profiles = [
        user.active_profile,
        user.current_in_progress_in_person_enrollment_profile,
      ].compact.uniq
      return if profiles.blank?

      profiles.each { |profile| profile.deactivate(:password_reset) }
      Funnel::DocAuth::ResetSteps.call(@user.id)
    end

    def extra_analytics_attributes
      EventDisavowal::BuildDisavowedEventAnalyticsAttributes.call(event)
    end
  end
end
