# frozen_string_literal: true

# Finds what a representative is asking for, from the code they handed to the person.
class RepresentativeCodeForm
  include ActiveModel::Model

  attr_reader :grant

  validate :validate_code
  validate :validate_person, if: -> { grant }

  # @param user [User] the person who was handed the code
  # @param name [String, nil] their name as it was verified, which the representative will see
  def initialize(user:, name:, code:)
    @user = user
    @name = name
    @code = code
  end

  def submit
    FormResponse.new(success: valid?, errors:, extra: extra_analytics_attributes)
  end

  private

  attr_reader :user, :name, :code

  def validate_code
    if rate_limiter.limited?
      add_error(:code, 'rate_limited')
    elsif (@grant = RepresentativeGrant.waiting_for(code)).nil?
      rate_limiter.increment!
      add_error(:code, 'unknown_code')
    end
  end

  def validate_person
    if grant.representative == user
      add_error(:code, 'own_request')
    elsif name.blank?
      add_error(:name, 'not_verified')
    elsif user.identities.not_deleted.where(service_provider: grant.issuer).none?
      # The service can't know whose records to open until the person has signed in to it once.
      add_error(:service, 'unknown_to_service')
    end
  end

  def add_error(attribute, code)
    errors.add(attribute, code, type: code.to_sym)
  end

  def rate_limiter
    @rate_limiter ||= RateLimiter.new(user:, rate_limit_type: :representative_code)
  end

  def extra_analytics_attributes
    { issuer: grant&.issuer, grant_id: grant&.uuid }
  end
end
