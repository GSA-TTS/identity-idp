# frozen_string_literal: true

class AccountShowPresenter
  attr_reader :user,
              :decrypted_pii,
              :locked_for_session,
              :pii,
              :sp_session_request_url,
              :authn_context,
              :sp_handoff_already_occurred,
              :sp_name

  delegate :identity_verified_with_facial_match?, to: :user

  def initialize(
    decrypted_pii:,
    sp_session_request_url:,
    authn_context:,
    sp_name:,
    user:,
    locked_for_session:,
    sp_handoff_already_occurred: false
  )
    @decrypted_pii = decrypted_pii
    @user = user
    @sp_name = sp_name
    @sp_session_request_url = sp_session_request_url
    @authn_context = authn_context
    @locked_for_session = locked_for_session
    @sp_handoff_already_occurred = sp_handoff_already_occurred
    @pii = determine_pii
  end

  def show_password_reset_partial?
    user.password_reset_profile.present?
  end

  def show_manage_personal_key_partial?
    user.has_recovery_code? && user.password_reset_profile.blank?
  end

  # During Phase 1 of personal key MFA deprecation, personal key MFA users can no
  # longer regenerate their personal key, so the reset/regenerate link is hidden.
  # See PersonalKeyPolicy#mfa_deprecated? for the full rationale.
  def show_regenerate_personal_key_action?
    !personal_key_mfa_deprecated?
  end

  def personal_key_mfa_deprecated?
    TwoFactorAuthentication::PersonalKeyPolicy.new(user).mfa_deprecated?
  end

  def show_service_provider_continue_partial?
    sp_name.present? && sp_session_request_url.present? && !sp_handoff_already_occurred
  end

  def showing_alerts?
    show_service_provider_continue_partial? ||
      show_password_reset_partial?
  end

  def active_profile?
    user.active_profile.present?
  end

  def active_profile_for_authn_context?
    return @active_profile_for_authn_context if defined?(@active_profile_for_authn_context)

    @active_profile_for_authn_context = active_profile? && (
      !authn_context.facial_match? || identity_verified_with_facial_match?
    )
  end

  def pending_idv?
    authn_context.identity_proofing? && !active_profile_for_authn_context?
  end

  def pending_ipp?
    !!user.pending_profile&.in_person_verification_pending?
  end

  def pending_gpo?
    !!user.pending_profile&.gpo_verification_pending?
  end

  def show_idv_partial?
    active_profile? || pending_idv? || pending_ipp? || pending_gpo?
  end

  # Whether the identity verification flow lets this user start from the account page. When
  # IdV requires an agency, it sends a user who has never had a profile back to the account page
  # unless an agency asked for verification
  # (IdvSessionConcern#redirect_unless_sp_requested_verification), so a Verify action would go
  # nowhere for that user.
  def can_start_idv_from_account?
    !IdentityConfig.store.idv_sp_required ||
      user.profiles.any? ||
      user.proofing_agent_user_awaiting_binding? ||
      authn_context.identity_proofing?
  end

  def formatted_ipp_due_date
    due_date = user.pending_in_person_enrollment&.due_date
    return nil if due_date.blank?

    I18n.l(
      due_date.in_time_zone(Idv::InPerson::ReadyToVerifyPresenter::USPS_SERVER_TIMEZONE),
      format: :event_date,
    )
  end

  def formatted_legacy_idv_date
    I18n.l(user.active_profile.created_at, format: :event_date)
  end

  def initiating_idv_sp
    @initiating_idv_sp ||= user.active_profile&.initiating_service_provider
  end

  def initiating_idv_sp_name
    initiating_idv_sp&.friendly_name
  end

  def connect_to_initiating_idv_sp_url
    return nil if !initiating_idv_sp.present?

    SpReturnUrlResolver.new(service_provider: initiating_idv_sp).post_idv_follow_up_url
  end

  def connected_to_initiating_idv_sp?
    return false if !initiating_idv_sp.present?

    identity = user.identities.find_by(service_provider: initiating_idv_sp.issuer)
    !!identity&.last_ial2_authenticated_at.present?
  end

  def show_unphishable_badge?
    MfaPolicy.new(user).unphishable?
  end

  def show_verified_badge?
    user.identity_verified?
  end

  def showing_any_badges?
    show_unphishable_badge? || show_verified_badge?
  end

  def backup_codes_generated_at
    user.backup_code_configurations.order(created_at: :asc).first&.created_at
  end

  def personal_key_generated_at
    user.personal_key_generated_at
  end

  def header_personalization
    return decrypted_pii.first_name if decrypted_pii.present?

    user.last_sign_in_email_address.email
  end

  def connected_apps
    user.connected_apps.includes([:service_provider_record, :email_address])
  end

  def connected_delegations
    @connected_delegations ||= user.connected_delegations.to_a
  end

  def show_connected_delegations?
    connected_delegations.any?
  end

  SuggestedService = Struct.new(:name, :seal, :url, :description, keyword_init: true)

  # Partner agencies listed under "More ways to use your account" on the Home tab.
  def suggested_services
    [
      ['Railroad Retirement Board', 'rrb', 'https://www.rrb.gov/',
       I18n.t('nds.dashboard_home.suggested_services.rrb')],
      ['Medicare.gov', 'medicare', 'https://www.medicare.gov/',
       I18n.t('nds.dashboard_home.suggested_services.medicare')],
      ['VA.gov and My HealtheVet', 'va', 'https://www.va.gov/',
       I18n.t('nds.dashboard_home.suggested_services.va')],
      ['Department of Labor', 'dol', 'https://www.dol.gov/',
       I18n.t('nds.dashboard_home.suggested_services.dol')],
      [
        'OPM Retirement Services',
        'opm',
        'https://www.opm.gov/retirement-center/',
        I18n.t('nds.dashboard_home.suggested_services.opm'),
      ],
      ['SAM.gov', 'sam', 'https://sam.gov/', I18n.t('nds.dashboard_home.suggested_services.sam')],
      ['Small Business Administration', 'sba', 'https://www.sba.gov/',
       I18n.t('nds.dashboard_home.suggested_services.sba')],
      ['USDA Farmers.gov', 'usda', 'https://www.farmers.gov/',
       I18n.t('nds.dashboard_home.suggested_services.usda')],
      [
        'DEA Diversion Control',
        'dea',
        'https://www.deadiversion.usdoj.gov/',
        I18n.t('nds.dashboard_home.suggested_services.dea'),
      ],
    ].map do |name, seal, url, description|
      SuggestedService.new(name:, seal: "agency-seals/#{seal}.webp", url:, description:)
    end
  end

  delegate :recent_events, :recent_devices, to: :user

  private

  PiiAccessor = RedactedStruct.new(
    :obfuscated,
    :full_name,
    :address1,
    :address2,
    :city,
    :state,
    :zipcode,
    :dob,
    :ssn,
    :phone,
    keyword_init: true,
  ).freeze

  def obfuscated_pii_accessor
    PiiAccessor.new(
      obfuscated: true,
      full_name: '***** **********',
      address1: '*************************',
      address2: '*************',
      state: '**',
      zipcode: '*****',
      dob: '******* **, ****',
      phone: '**********',
    )
  end

  def decrypted_pii_accessor
    PiiAccessor.new(
      obfuscated: false,
      full_name: "#{@decrypted_pii.first_name} #{@decrypted_pii.last_name}",
      address1: @decrypted_pii.address1,
      address2: @decrypted_pii.address2,
      city: @decrypted_pii.city,
      state: @decrypted_pii.state,
      zipcode: @decrypted_pii.zipcode,
      dob: DateParser.parse_legacy(@decrypted_pii.dob).to_formatted_s(:long),
      ssn: @decrypted_pii.ssn,
      phone: @decrypted_pii.phone,
    )
  end

  def determine_pii
    return PiiAccessor.new unless active_profile?
    if decrypted_pii.present? && !@locked_for_session
      decrypted_pii_accessor
    else
      obfuscated_pii_accessor
    end
  end
end
