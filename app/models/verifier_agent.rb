# frozen_string_literal: true

# An employee whom an agency authorized, in the Partner Portal, to verify people
# in person. The Partner Portal owns the roster and pushes it whole for a team
# (VerifierAgents::RosterUpdater); a row is linked to a Login.gov account by
# UUID or confirmed email. Every agent request checks #active? again, so an
# entry removed from the roster, past its expiry, or whose training is out of
# date is refused at once.
class VerifierAgent < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :agency, optional: true
  has_many :verifications, class_name: 'VerifierAgentVerification', dependent: :restrict_with_error

  validates :dashboard_id, :team_uuid, :name, :location_id, :expires_at, :trained_on, presence: true
  validates :dashboard_id, uniqueness: true
  validates :location_id, length: { maximum: 64 }
  validates :name, length: { maximum: 255 }

  scope :authorized, -> { where.not(user_id: nil).where('expires_at > ?', Time.zone.now) }

  # NIST SP 800-63A-4 section 3.12: proofing agents are assessed on comparing
  # faces, and "SHALL be reassessed on an annual basis".
  def self.training_term
    IdentityConfig.store.verifier_agents_training_valid_days.days
  end

  # @return [VerifierAgent, nil] The signed-in user's active roster entry, if
  #   their team is still allowed to have agents.
  def self.active_for(user)
    return nil if user.nil?
    authorized.where(user_id: user.id).order(expires_at: :desc).find(&:active?)
  end

  # @return [VerifierAgent, nil] An entry that would be active had its training
  #   not lapsed, so the app can tell the agent what to do about it.
  def self.untrained_for(user)
    return nil if user.nil? || active_for(user)
    authorized.where(user_id: user.id).order(expires_at: :desc).find(&:team_allowed?)
  end

  def active?
    user_id.present? && expires_at.future? && trained? && team_allowed?
  end

  def trained?
    trained_on.present? && trained_until >= Time.zone.today
  end

  # The last day the agent's assessment counts.
  def trained_until
    trained_on + self.class.training_term
  end

  def team_allowed?
    VerifierAgents::AllowedTeams.allowed?(team_uuid)
  end

  def agency_name
    VerifierAgents::AllowedTeams.agency_name(team_uuid) || agency&.name
  end
end
