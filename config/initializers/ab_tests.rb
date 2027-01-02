# frozen_string_literal: true

require 'ab_test'

module AbTests
  def self.document_capture_session_uuid_discriminator(
    service_provider:,
    session:,
    user:,
    user_session:
  )
    # For users doing hybrid handoff, their document capture session uuid
    # will be stored in session. See Idv::HybridMobile::EntryController
    if session[:document_capture_session_uuid].present?
      return session[:document_capture_session_uuid]
    end

    return unless user_has_idv_session?(user:, user_session:)

    Idv::Session.new(
      current_user: user,
      service_provider:,
      user_session:,
    ).document_capture_session_uuid
  end

  def self.verify_info_step_document_capture_session_uuid_discriminator(
    service_provider:,
    user:,
    user_session:
  )
    return unless user_has_idv_session?(user:, user_session:)

    Idv::Session.new(
      current_user: user,
      service_provider:,
      user_session:,
    ).verify_info_step_document_capture_session_uuid
  end

  def self.user_has_idv_session?(user:, user_session:)
    user && user_session&.key?(:idv)
  end

  # @returns [Hash]
  def self.all
    constants.index_with { |test_name| const_get(test_name) }
  end

  # This "test" will permanently be in place to allow a graceful transition from TrueID being the
  # sole vendor to a multi-vendor configuration.
  DOC_AUTH_VENDOR = AbTest.new(
    experiment_name: 'Doc Auth Vendor',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.doc_auth_vendor_default.to_sym,
    buckets: ->(config) do
      {
        socure: config.doc_auth_vendor_switching_enabled ?
          config.doc_auth_vendor_socure_percent : 0,
        lexis_nexis: config.doc_auth_vendor_switching_enabled ?
          config.doc_auth_vendor_lexis_nexis_percent : 0,
        lexis_nexis_ddp: config.doc_auth_vendor_switching_enabled ?
          config.doc_auth_vendor_lexis_nexis_ddp_percent : 0,
        incode: config.doc_auth_vendor_switching_enabled ?
          config.doc_auth_vendor_incode_percent : 0,
      }.compact
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    user&.uuid
  end.freeze

  # This "test" will permanently be in place to allow a graceful transition from TrueID being the
  # sole vendor to a multi-vendor configuration.
  DOC_AUTH_SELFIE_VENDOR = AbTest.new(
    experiment_name: 'Doc Auth with Selfie Vendor',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.doc_auth_selfie_vendor_default.to_sym,
    buckets: ->(config) do
      {
        incode: config.doc_auth_selfie_vendor_switching_enabled ?
          config.doc_auth_selfie_vendor_incode_percent : 0,
        socure: config.doc_auth_selfie_vendor_switching_enabled ?
          config.doc_auth_selfie_vendor_socure_percent : 0,
        lexis_nexis: config.doc_auth_selfie_vendor_switching_enabled ?
          config.doc_auth_selfie_vendor_lexis_nexis_percent : 0,
        lexis_nexis_ddp: config.doc_auth_selfie_vendor_switching_enabled ?
          config.doc_auth_selfie_vendor_lexis_nexis_ddp_percent : 0,
      }.compact
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    user&.uuid
  end.freeze

  ACUANT_SDK = AbTest.new(
    experiment_name: 'Acuant SDK Upgrade',
    should_log: /^idv/i,
    buckets: ->(config) do
      {
        use_alternate_sdk: config.idv_acuant_sdk_upgrade_a_b_testing_enabled ?
          config.idv_acuant_sdk_upgrade_a_b_testing_percent :
          0,
      }
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    document_capture_session_uuid_discriminator(service_provider:, session:, user:, user_session:)
  end.freeze

  ACCOUNT_CREATION_TMX_PROCESSED = AbTest.new(
    experiment_name: 'Account Creation Threat Metrix Processed',
    should_log: [
      :account_creation_tmx_result,
    ].to_set,
    buckets: ->(config) do
      {
        account_creation_tmx_processed: config.account_creation_tmx_processed_percent,
      }
    end,
  ) do |user:, user_session:, **|
    user&.uuid
  end.freeze

  # Percentage rollout controlling which eligible mobile users are automatically prompted to set up
  # a passkey during account creation. Buckets deterministically
  # on user UUID, so a given user gets the same answer on every request, and raising the percent
  # only ever adds users to the rollout.
  PASSKEY_AUTO_PROMPT = AbTest.new(
    experiment_name: 'Account Creation Passkey Auto Prompt',
    buckets: ->(config) do
      {
        auto_passkey_prompt: config.account_creation_passkey_auto_prompt_percent,
      }
    end,
  ) do |user:, **|
    user&.uuid
  end.freeze

  PASSKEY_AUTH = AbTest.new(
    experiment_name: 'Passkey Authentication',
    should_log: [
      'Email and Password Authentication',
      'Multi-Factor Authentication: enter webAuthn authentication visited',
      :passkey_authentication_initiated,
      'Multi-Factor Authentication',
      'User marked authenticated',
    ].to_set,
    buckets: ->(config) do
      {
        passkey_authentication: config.passkey_auth_ab_test_percentage,
      }
    end,
  ) do |user:, user_session:, **|
    user.uuid
  end.freeze

  PROOFING_VENDOR = AbTest.new(
    experiment_name: 'Proofing Vendor',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.idv_resolution_default_vendor,
    buckets: ->(config) do
      {
        socure_kyc: config.idv_resolution_vendor_switching_enabled ?
          config.idv_resolution_vendor_socure_kyc_percent : 0,
        instant_verify: config.idv_resolution_vendor_switching_enabled ?
          config.idv_resolution_vendor_instant_verify_percent : 0,
        instant_verify_ddp: config.idv_resolution_vendor_switching_enabled ?
          config.idv_resolution_vendor_instant_verify_ddp_percent : 0,
      }
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    verify_info_step_document_capture_session_uuid_discriminator(
      service_provider:, user:, user_session:,
    )
  end.freeze

  PROOFING_AGENT_PROOFING_VENDOR = AbTest.new(
    experiment_name: 'Proofing Agent Proofing Vendor',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.idv_resolution_default_vendor,
    buckets: ->(config) do
      {
        socure_kyc: config.idv_resolution_vendor_switching_enabled ?
          config.idv_resolution_vendor_socure_kyc_percent : 0,
        instant_verify: config.idv_resolution_vendor_switching_enabled ?
          config.idv_resolution_vendor_instant_verify_percent : 0,
        instant_verify_ddp: config.idv_resolution_vendor_switching_enabled ?
          config.idv_resolution_vendor_instant_verify_ddp_percent : 0,
      }
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    user&.uuid
  end.freeze

  PHONE_FINDER_RDP_VERSION = AbTest.new(
    experiment_name: 'phone_finder_rdp_version',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.idv_rdp_version_default,
    buckets: ->(config) do
      {
        rdp_v2: config.idv_rdp_version_switching_enabled ?
              config.idv_rdp_version_v2_percent : 0,
        rdp_v3: config.idv_rdp_version_switching_enabled ?
              config.idv_rdp_version_v3_percent : 0,
      }
    end,
  ) do |user:, user_session:, **|
    user&.uuid
  end.freeze

  # This "test" will permanently be in place to allow a multi-vendor configuration.
  DOC_AUTH_PASSPORT_VENDOR = AbTest.new(
    experiment_name: 'Doc Auth Passport Vendor',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.doc_auth_passport_vendor_default.to_sym,
    buckets: ->(config) do
      {
        socure: config.doc_auth_passport_vendor_switching_enabled ?
          config.doc_auth_passport_vendor_socure_percent : 0,
        lexis_nexis: config.doc_auth_passport_vendor_switching_enabled ?
          config.doc_auth_passport_vendor_lexis_nexis_percent : 0,
        lexis_nexis_ddp: config.doc_auth_passport_vendor_switching_enabled ?
          config.doc_auth_passport_vendor_lexis_nexis_ddp_percent : 0,
        incode: config.doc_auth_passport_vendor_switching_enabled ?
          config.doc_auth_passport_vendor_incode_percent : 0,
      }.compact
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    user&.uuid
  end.freeze

  # This "test" will permanently be in place to allow a multi-vendor configuration.
  DOC_AUTH_PASSPORT_SELFIE_VENDOR = AbTest.new(
    experiment_name: 'Doc Auth Passport with Selfie Vendor',
    should_log: /^idv/i,
    default_bucket: IdentityConfig.store.doc_auth_passport_selfie_vendor_default.to_sym,
    buckets: ->(config) do
      {
        incode: config.doc_auth_passport_selfie_vendor_switching_enabled ?
          config.doc_auth_passport_selfie_vendor_incode_percent : 0,
        socure: config.doc_auth_passport_selfie_vendor_switching_enabled ?
          config.doc_auth_passport_selfie_vendor_socure_percent : 0,
        lexis_nexis: config.doc_auth_passport_selfie_vendor_switching_enabled ?
          config.doc_auth_passport_selfie_vendor_lexis_nexis_percent : 0,
        lexis_nexis_ddp: config.doc_auth_passport_selfie_vendor_switching_enabled ?
          config.doc_auth_passport_selfie_vendor_lexis_nexis_ddp_percent : 0,
      }.compact
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    user&.uuid
  end.freeze

  # This will allow us to slowly increase compromised password checks for sign in.
  SIGNIN_PASSWORD_COMPROMISED = AbTest.new(
    experiment_name: 'Sign In Password Compromised check',
    should_log: [
      'Email and Password Authentication',
    ].to_set,
    buckets: ->(config) { { check_password: config.sign_in_password_compromised_percent_tested } },
  ) do |service_provider:, session:, user:, user_session:, **|
    user&.uuid
  end.freeze

  HYBRID_MOBILE_TMX_PROCESSED = AbTest.new(
    experiment_name: 'Hybrid Mobile ThreatMetrix',
    should_log: /^idv/i,
    buckets: ->(config) do
      {
        hybrid_mobile_tmx_processed: config.hybrid_mobile_tmx_processed_percent,
      }
    end,
  ) do |service_provider:, session:, user:, user_session:, **|
    document_capture_session_uuid_discriminator(service_provider:, session:, user:, user_session:)
  end.freeze

  DOC_AUTH_MDL = AbTest.new(
    experiment_name: 'Doc Auth Mobile Driver License Enabled',
    should_log: /^idv/i,
    buckets: ->(config) do
      {
        mdl_enabled: config.idv_doc_auth_mdl_enabled_percent,
      }
    end,
  ) do |user:, user_session:, **|
    user&.uuid
  end.freeze

  CLEAR1_ALLOWED = AbTest.new(
    experiment_name: 'Clear1 Inherited Proofing Allowed',
    should_log: /^idv/i,
    buckets: ->(config) do
      {
        idv_clear1_allowed: config.idv_clear1_enabled_percent,
      }
    end,
  ) do |user:, user_session:, **|
    user&.uuid
  end.freeze

  SUPERIOR_EVIDENCE_SKIP_PHONE_VERIFICATION_ALLOWED = AbTest.new(
    experiment_name: 'Skip phone verification with superior evidence',
    should_log: /^idv/i,
    buckets: ->(config) do
      {
        allowed: config.idv_superior_evidence_skip_phone_verification_enabled_percent,
      }
    end,
  ) do |user:, user_session:, **|
    user&.uuid
  end.freeze

  ITIN_ENABLED = AbTest.new(
    experiment_name: 'ITIN enabled',
    should_log: /^idv/i,
    buckets: ->(config) do
      {
        idv_itin_enabled: config.idv_itin_enabled_percentage,
      }
    end,
  ) do |user:, user_session:, **|
    user&.uuid
  end.freeze

  # The bucket depends on the email address, so that it is the same before there is a user, in
  # whichever browser the link is opened, and whether or not the address has an account.
  SIGN_UP_EMAIL_CODE = AbTest.new(
    experiment_name: 'Sign Up Email Code',
    should_log: [
      'User Registration: Email Submitted',
      'User Registration: Email Confirmation',
      'User Registration: User Fully Registered',
      :sign_up_email_code_submitted,
    ].to_set,
    buckets: ->(config) { { email_code: config.sign_up_email_code_percent } },
  ) do |session:, user:, **|
    if user.present? && !user.is_a?(AnonymousUser)
      user.email_addresses.min_by(&:id)&.email_fingerprint
    else
      session[:sign_up_link_email_fingerprint] || session[:sign_up_email_fingerprint]
    end
  end.freeze
end
