# frozen_string_literal: true

# A person approves what a representative asked for. They can take things out and never add to it.
class RepresentativeApprovalForm < RepresentativeCodeForm
  DAYS = 1..365

  validate :validate_scopes, if: -> { grant }
  validate :validate_days

  # @param days [Integer] how long the representative can act for the person
  def initialize(scopes:, days:, **)
    super(**)
    @scopes = Array(scopes).uniq
    @days = days
  end

  def submit
    success = valid? && approve

    FormResponse.new(
      success:,
      errors:,
      extra: { **extra_analytics_attributes, scopes: (scopes if success), days: (days if success) },
    )
  end

  private

  attr_reader :scopes, :days

  def validate_scopes
    add_error(:scopes, 'unknown_scope') if scopes.empty? || (scopes - grant.scopes).present?
  end

  def validate_days
    add_error(:days, 'invalid_days') if !DAYS.include?(days)
  end

  def approve
    approved = grant.approve!(
      person: user, person_name: name, scopes:, expires_at: days.days.from_now,
    )
    add_error(:code, 'unknown_code') if !approved
    approved
  end
end
