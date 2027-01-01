# frozen_string_literal: true

# An account an authorized person has enrolled for testing in production. See
# docs/test-accounts.md.
#
# A test account is given a made-up TestIdentity instead of a Profile, so everything that asks
# whether a person is verified keeps answering no. Enrollment is permanent: an account that has
# ended, or been revoked, is refused. It never turns back into an ordinary account.
class TestAccount < ApplicationRecord
  belongs_to :user, optional: true

  validates :user_id, uniqueness: true
  validates :owner, :enrolled_by, :reason, :expires_at, presence: true
  validate :owner_did_not_enroll_themselves
  validate :identity_configured
  validate :expires_within_limit, if: :expires_at_changed?
  validate :user_has_no_history, on: :create

  def self.enabled?
    IdentityConfig.store.test_accounts_enabled
  end

  def identity
    TestIdentity.find(identity_key)
  end

  def permitted_for?(service_provider)
    refusal_reason(service_provider).nil?
  end

  # @return [Symbol, nil] why the account may not be used with the service provider
  def refusal_reason(service_provider)
    if !self.class.enabled?
      :disabled
    elsif revoked_at.present?
      :revoked
    elsif !expires_at.future?
      :expired
    elsif identity.nil?
      :identity_unavailable
    elsif !service_provider&.test_accounts_allowed?
      :service_provider_not_allowed
    end
  end

  private

  def owner_did_not_enroll_themselves
    return if owner.blank? || !owner.casecmp?(enrolled_by.to_s)
    errors.add(:enrolled_by, 'must be a different person from the owner', type: :same_as_owner)
  end

  def identity_configured
    return if identity
    errors.add(:identity_key, 'is not a usable test identity', type: :not_configured)
  end

  def expires_within_limit
    max_days = IdentityConfig.store.test_accounts_max_valid_days
    return if expires_at.blank? || expires_at.between?(Time.zone.now, max_days.days.from_now)
    errors.add(:expires_at, "must be within the next #{max_days} days", type: :out_of_range)
  end

  # Only a dedicated account can be enrolled, so that a real person's verified information or
  # agency connections are never mixed with a test.
  def user_has_no_history
    if user.nil?
      errors.add(:user, 'was not found', type: :not_found)
    elsif user.profiles.exists? || user.identities.exists?
      errors.add(
        :user, 'has been verified or used with an agency before; use a new account',
        type: :has_history
      )
    end
  end
end
