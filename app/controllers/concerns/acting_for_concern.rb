# frozen_string_literal: true

# Who the signed-in user can act for at the service they are signing in to.
module ActingForConcern
  ONESELF = 'self'

  private

  # @return [Array<RepresentativeGrant>]
  def acting_for_grants
    @acting_for_grants ||= current_user.grants_as_representative.active
      .where(issuer: sp_session[:issuer]).order(:approved_at).select(&:person_identity)
  end

  # @return [RepresentativeGrant, nil] the one the user chose. It is nil if they sign in for
  #   themselves, if they haven't chosen yet, or if it has ended since.
  def chosen_grant
    acting_for_grants.find { |grant| grant.uuid == sp_session[:acting_for] }
  end

  def acting_for_choice_needed?
    sp_session[:acting_for] != ONESELF && acting_for_grants.any? && !chosen_grant
  end
end
