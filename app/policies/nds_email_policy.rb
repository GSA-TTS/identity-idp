# frozen_string_literal: true

# Decides who gets the NDS versions of emails.
class NDSEmailPolicy
  # @param [User, nil] user
  def initialize(user = nil)
    @user = user
  end

  # During a request, emails match the UI that the user is viewing. Jobs and scripts have no browser
  # to check, so there it depends on whether everyone gets the NDS UI, or else on whether the user
  # came from an allowlisted service provider.
  def nds?
    return Current.nds_layout? if Current.nds_layout_check
    IdentityConfig.store.nds_look_and_feel_enabled || from_allowed_service_provider?
  end

  private

  attr_reader :user

  # An identity is only created when someone finishes signing in to a service provider. Until then,
  # these other records show where they came from.
  def from_allowed_service_provider?
    issuers = IdentityConfig.store.nds_look_and_feel_allowed_sp_issuers
    return false if user.blank? || issuers.blank?

    user.identities.exists?(service_provider: issuers) ||
      user.profiles.exists?(initiating_service_provider_issuer: issuers) ||
      user.in_person_enrollments.exists?(issuer: issuers) ||
      issuers.include?(user.account_reset_request&.requesting_issuer)
  end
end
