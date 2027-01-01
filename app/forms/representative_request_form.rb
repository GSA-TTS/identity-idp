# frozen_string_literal: true

# Asks to act for someone. It says at which service and for what, and not for whom.
class RepresentativeRequestForm
  include ActiveModel::Model

  attr_reader :grant

  validate :validate_scopes
  validate :validate_name
  validate :validate_waiting

  # @param user [User] the representative
  # @param name [String, nil] their name as it was verified, which the person will see
  # @param service [RepresentativeService, nil]
  def initialize(user:, name:, service:, scopes:)
    @user = user
    @name = name
    @service = service
    @scopes = Array(scopes).uniq
  end

  def submit
    success = valid?
    if success
      @grant = RepresentativeGrant.request!(
        representative: user, representative_name: name, issuer: service.issuer, scopes:,
      )
    end

    FormResponse.new(
      success:,
      errors:,
      extra: { issuer: service&.issuer, grant_id: grant&.uuid, scopes: grant&.scopes },
    )
  end

  private

  attr_reader :user, :name, :service, :scopes

  def validate_scopes
    if service.nil?
      add_error(:service, 'unknown_service')
    elsif scopes.empty? || (scopes - service.scopes).present?
      add_error(:scopes, 'unknown_scope')
    end
  end

  def validate_name
    add_error(:name, 'not_verified') if name.blank?
  end

  def validate_waiting
    return if user.grants_as_representative.waiting.count < RepresentativeGrant::MAX_WAITING

    add_error(:user, 'too_many_waiting')
  end

  def add_error(attribute, code)
    errors.add(attribute, code, type: code.to_sym)
  end
end
