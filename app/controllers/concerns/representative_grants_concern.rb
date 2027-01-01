# frozen_string_literal: true

module RepresentativeGrantsConcern
  # @return [String, nil] the signed-in user's name as it was verified. It is nil if their identity
  #   isn't verified, or if they signed in without the password that unlocks it.
  def verified_name
    profile = current_user.active_profile
    pii = Pii::Cacher.new(current_user, user_session).fetch(profile.id) if profile
    "#{pii.first_name} #{pii.last_name}" if pii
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
