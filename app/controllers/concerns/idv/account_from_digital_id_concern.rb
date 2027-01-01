# frozen_string_literal: true

module Idv
  # Makes the account for a check that someone with no account started in the native app
  # (CaptureWithoutAccountConcern), once their wallet ID or passport is verified, and signs the app
  # in to it. The account has no email address and no password. The app adds a passkey to it next.
  #
  # The account is always new. An ID names a person and not an account, and two people can share a
  # name and a date of birth, so the ID must not open an account that somebody already has.
  module AccountFromDigitalIdConcern
    extend ActiveSupport::Concern
    include CaptureWithoutAccountConcern
    include NewDeviceConcern

    private

    # @return [String, nil] 'new', which tells the app that it is signed in to a new account
    def make_account_for_verified_id
      user = document_capture_session.with_lock do
        next if document_capture_session.user
        document_capture_session.update!(user: User.new(email_language: I18n.locale))
        document_capture_session.user
      end
      return if user.nil?

      sign_in_to_new_account(user)
      analytics.app_digital_id_account_created(user_id: user.uuid)
      'new'
    end

    # Whether the app is still signed in to the account its own check made, and that account has no
    # second factor yet. Until it has one, this session is the only way into the account.
    def signed_in_to_new_account?
      capture_session_started_here? &&
        current_user.present? &&
        current_user == document_capture_session.user &&
        !MfaPolicy.new(current_user).two_factor_enabled?
    end

    # Anyone already signed in is signed out first, so nothing in their user_session carries over.
    def sign_in_to_new_account(user)
      sign_out(:user)
      sign_in(user)
      set_new_device_session(false)
      user_session[:in_account_creation_flow] = true
      create_user_event(:account_created, user)
    end
  end
end
