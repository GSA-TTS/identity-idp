# frozen_string_literal: true

# An employee whom an agency authorized, in the Partner Portal, to verify people
# in person. The Partner Portal owns the roster and pushes it whole for a team
# (VerifierAgents::RosterUpdater); a row is linked to a Login.gov account by
# UUID or confirmed email. Every agent request checks #active? again, so an
# entry removed from the roster, or past its expiry, is refused at once.
class VerifierAgent < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :agency, optional: true
  has_many :verifications, class_name: 'VerifierAgentVerification', dependent: :restrict_with_error

  validates :dashboard_id, :team_uuid, :name, :location_id, :expires_at, presence: true
  validates :dashboard_id, uniqueness: true
  validates :location_id, length: { maximum: 64 }
  validates :name, length: { maximum: 255 }

  scope :active, -> { where.not(user_id: nil).where('expires_at > ?', Time.zone.now) }

  # @return [VerifierAgent, nil] The signed-in user's active roster entry, if
  #   their team is still allowed to have agents.
  def self.active_for(user)
    return nil if user.nil?
    active.where(user_id: user.id).order(expires_at: :desc).find(&:team_allowed?)
  end

  def active?
    user_id.present? && expires_at.future? && team_allowed?
  end

  def team_allowed?
    VerifierAgents::AllowedTeams.allowed?(team_uuid)
  end

  def agency_name
    VerifierAgents::AllowedTeams.agency_name(team_uuid) || agency&.name
  end
end
