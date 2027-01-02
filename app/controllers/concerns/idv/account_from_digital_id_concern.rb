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
      begin_verification if verification_offered?
      analytics.app_digital_id_account_created(user_id: user.uuid)
      'new'
    end

    # Whether the ID can go on to verify the person. Where people may verify only when a partner
    # asks (idv_sp_required), the app cannot offer it, because no partner sent this person.
    def verification_offered?
      IdentityConfig.store.native_app_digital_id_verification_enabled &&
        Idv::DigitalEvidence.enabled? &&
        FeatureManagement.idv_available? &&
        !IdentityConfig.store.idv_sp_required
    end

    # @return ['ssn', 'selfie', nil] What the app asks for after the ID. Nil when this ID cannot
    #   verify the person, who still has the account.
    def verification_step_after_id
      return if !verification_offered?
      _pathway, missing = Idv::DigitalEvidence.pathway_for(document_capture_session.load_result)
      if missing.nil?
        'ssn'
      elsif missing == 'selfie_required' && IdentityConfig.store.passport_chip_portrait_requested
        'selfie'
      end
    end

    # Puts the account at the document step, waiting for this check. That is where the website has
    # a person when it hands them to the app.
    def begin_verification
      Idv::Session.new(user_session:, current_user:, service_provider: current_sp).tap do |idv|
        idv.proofing_started_at = Time.zone.now.iso8601
        idv.welcome_visited = true
        # Given when the check was started. With none, the steps that follow refuse to go on.
        idv.idv_consent_given_at =
          session.dig(CaptureWithoutAccountConcern::HELD_CAPTURE_SESSION_KEY, 'consent_given_at')
        idv.document_capture_session_uuid = document_capture_session.uuid
        idv.flow_path = 'hybrid'
      end
    end

    # Whether the app is still signed in to the account its own check made, and that account has no
    # second factor yet. Until it has one, this session is the only way into the account.
    def signed_in_to_new_account?
      current_user.present? &&
        capture_session_started_here? &&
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
