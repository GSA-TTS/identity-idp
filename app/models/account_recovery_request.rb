# frozen_string_literal: true

class AccountRecoveryRequest < ApplicationRecord
  belongs_to :user

  REQUESTED = 'requested'
  WAITING = 'waiting'
  GRANTED = 'granted'
  LINK_VERIFIED = 'link_verified'
  PASSWORD_VERIFIED = 'password_verified'
  REPLACEMENT_MFA_PENDING = 'replacement_mfa_pending'
  COMPLETED = 'completed'
  CANCELLED = 'cancelled'
  EXPIRED = 'expired'

  # Keep state changes behind the locked transition methods, not enum bang methods.
  enum :state, {
    requested: REQUESTED,
    waiting: WAITING,
    granted: GRANTED,
    link_verified: LINK_VERIFIED,
    password_verified: PASSWORD_VERIFIED,
    replacement_mfa_pending: REPLACEMENT_MFA_PENDING,
    completed: COMPLETED,
    cancelled: CANCELLED,
    expired: EXPIRED,
  }, validate: true, instance_methods: false

  ACTIVE_STATES = [
    REQUESTED,
    WAITING,
    GRANTED,
    LINK_VERIFIED,
    PASSWORD_VERIFIED,
    REPLACEMENT_MFA_PENDING,
  ].freeze

  TERMINAL_STATES = [COMPLETED, CANCELLED, EXPIRED].freeze

  # States in which existing MFA is suspended while the user adds a replacement.
  REPLACEMENT_MFA_WINDOW_STATES = [PASSWORD_VERIFIED, REPLACEMENT_MFA_PENDING].freeze

  CANCEL_REASON_USER_CANCELLED = 'user_cancelled'
  CANCEL_REASON_MFA_USED = 'mfa_used'
  CANCEL_REASON_INELIGIBLE = 'ineligible'
  FAILURE_REASON_TOKEN_NOT_REDEEMED = 'token_not_redeemed'
  FAILURE_REASON_REPLACEMENT_MFA_NOT_ADDED = 'replacement_mfa_not_added'

  TRANSITIONS = {
    REQUESTED => [WAITING, CANCELLED, EXPIRED],
    WAITING => [GRANTED, CANCELLED, EXPIRED],
    GRANTED => [LINK_VERIFIED, CANCELLED, EXPIRED],
    LINK_VERIFIED => [PASSWORD_VERIFIED, CANCELLED, EXPIRED],
    PASSWORD_VERIFIED => [REPLACEMENT_MFA_PENDING],
    REPLACEMENT_MFA_PENDING => [COMPLETED],
  }.freeze

  STATE_TIMESTAMPS = {
    REQUESTED => :requested_at,
    GRANTED => :granted_at,
    LINK_VERIFIED => :link_verified_at,
    PASSWORD_VERIFIED => :password_verified_at,
    COMPLETED => :completed_at,
    CANCELLED => :cancelled_at,
    EXPIRED => :expired_at,
  }.freeze

  scope :active, -> {
    where(
      completed_at: nil,
      cancelled_at: nil,
      expired_at: nil,
    )
  }

  def self.active_for_user(user)
    active.where(user: user).order(requested_at: :asc).first
  end

  # @param fingerprint [String] keyed fingerprint of a raw token
  def self.active_for_token_fingerprint(fingerprint)
    return nil if fingerprint.blank?

    active.find_by(token_fingerprint: fingerprint)
  end

  def active?
    ACTIVE_STATES.include?(state)
  end

  def self.replacement_mfa_window
    IdentityConfig.store.account_recovery_replacement_mfa_window_hours.hours
  end

  def replacement_mfa_pending?
    active? && state == REPLACEMENT_MFA_PENDING && !replacement_mfa_window_lapsed?
  end

  def replacement_mfa_expires_at
    password_verified_at && password_verified_at + self.class.replacement_mfa_window
  end

  def replacement_mfa_window_lapsed?(now: Time.zone.now)
    return false unless REPLACEMENT_MFA_WINDOW_STATES.include?(state)

    replacement_mfa_expires_at.blank? || replacement_mfa_expires_at <= now
  end

  def terminal?
    TERMINAL_STATES.include?(state)
  end

  def can_transition_to?(next_state)
    TRANSITIONS.fetch(state, []).include?(next_state.to_s)
  end

  def transition_to!(next_state, **attributes)
    next_state = next_state.to_s
    raise ArgumentError, "unknown state: #{next_state}" unless self.class.states.key?(next_state)

    change_state!(next_state, **attributes) { can_transition_to?(next_state) }
  end

  def wait!
    transition_to!(WAITING)
  end

  def cancel!(reason:)
    transition_to!(CANCELLED, cancel_reason: reason, **cleared_token_attributes)
  end

  def expire!(reason: nil)
    transition_to!(EXPIRED, failure_reason: reason, **cleared_token_attributes)
  end

  # TRANSITIONS keep a request with suspended MFA from ending any way other than
  # completion, so a lapsed window is its one other exit. Caller must restore
  # the suspended MFA in the same transaction.
  # @return [Boolean] whether the request was expired
  def expire_replacement_mfa_window!(now: Time.zone.now)
    change_state!(EXPIRED, failure_reason: FAILURE_REASON_REPLACEMENT_MFA_NOT_ADDED) do
      replacement_mfa_window_lapsed?(now:)
    end
  end

  def token_valid?
    token_fingerprint.present? && !token_expired?
  end

  def token_expired?
    token_expires_at.blank? || token_expires_at <= Time.zone.now
  end

  def awaiting_link_redemption?
    [REQUESTED, WAITING, GRANTED].include?(state)
  end

  private

  # The only writer of state. The guard runs against the locked row, so a
  # request changed by another process is never transitioned from stale data.
  # @yieldreturn [Boolean] whether the change is still permitted
  # @return [Boolean] whether the state changed
  def change_state!(next_state, **attributes)
    with_lock do
      next false unless yield

      timestamp_column = STATE_TIMESTAMPS[next_state]
      attributes[timestamp_column] ||= Time.zone.now if timestamp_column

      update!(state: next_state, **attributes)
      true
    end
  end

  def cleared_token_attributes
    {
      token_fingerprint: nil,
      token_expires_at: nil,
    }
  end
end
