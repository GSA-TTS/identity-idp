# frozen_string_literal: true

module RepresentativeGrantsConcern
  # @return [String, nil] the signed-in user's name as it was verified. It is nil if their identity
  #   isn't verified, or if they signed in without the password that unlocks it.
  def verified_name
    profile = current_user.active_profile
    pii = Pii::Cacher.new(current_user, user_session).fetch(profile.id) if profile
    "#{pii.first_name} #{pii.last_name}" if pii
  end

  # Someone who signed in without their password enters it first, and then comes back.
  def prompt_for_password_if_name_locked
    return if verified_name || !current_user.identity_verified?

    user_session[:stored_location] = request.url
    redirect_to capture_password_url
  end

  # Tells the person, in their account history and by email, that someone can act for them now.
  def notify_of_representative(grant)
    _event, disavowal_token = create_user_event_with_disavowal(:representative_added)

    current_user.confirmed_email_addresses.each do |email_address|
      UserMailer.with(user: current_user, email_address:).representative_added(
        representative_name: grant.representative_name,
        service_name: grant.service.name,
        disavowal_token:,
      ).deliver_now_or_later
    end
  end

  # @param result [FormResponse] one that did not succeed
  # @return [String]
  def representative_error_message(result)
    # i18n-tasks-use t('representatives.errors.invalid_days')
    # i18n-tasks-use t('representatives.errors.not_verified')
    # i18n-tasks-use t('representatives.errors.own_request')
    # i18n-tasks-use t('representatives.errors.rate_limited')
    # i18n-tasks-use t('representatives.errors.unknown_code')
    # i18n-tasks-use t('representatives.errors.unknown_scope')
    # i18n-tasks-use t('representatives.errors.unknown_to_service')
    t("representatives.errors.#{result.first_error_message}", app_name: APP_NAME)
  end

  # @return [RepresentativeGrant, nil] one of the user's own, on either side, that has not ended
  def find_current_grant(uuid)
    grants = current_user.grants_as_person.or(current_user.grants_as_representative)
    grants.current.find_by(uuid:)
  end

  def end_grant(grant)
    ended_by_person = grant.person == current_user
    grant.end!
    analytics.representative_grant_ended(
      issuer: grant.issuer,
      grant_id: grant.uuid,
      ended_by: ended_by_person ? 'person' : 'representative',
    )

    if ended_by_person
      create_user_event(:representative_removed)
    elsif grant.person
      # Leaves out the representative's device and location.
      UserEventCreator.new(current_user: grant.person)
        .create_out_of_band_user_event(:representative_removed)
    end
  end
end
