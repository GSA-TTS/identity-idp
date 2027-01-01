# frozen_string_literal: true

# The whole set of an agency's public keys, which the Partner Portal sends after every change. A
# key that is left out is no longer used for anything new. What was already sealed to it still is,
# so the agency keeps the private half until it has opened those.
class HostedFormKeysForm
  include ActiveModel::Model

  PARTS = { 'seal' => :sealing_jwk, 'sign' => :signing_jwk }.freeze

  attr_reader :agency

  validate :validate_current
  validate :validate_public
  validate :validate_points, unless: :failed?
  validate :validate_different, unless: :failed?

  # @param [Hash, nil] current and spare each have the JWKs `seal` and `sign`
  def initialize(agency:, current:, spare: nil)
    @agency = agency
    @keys = { 'current' => current, 'spare' => spare }.compact_blank
  end

  # @return [FormResponse]
  def submit
    success = valid?
    save if success

    FormResponse.new(
      success:, errors:, extra: { issuer: agency.issuer, key_count: keys.size },
    )
  end

  private

  attr_reader :keys

  def save
    HostedFormKey.transaction do
      HostedFormKey.where(issuer: agency.issuer).lock.delete_all
      keys.each do |role, parts|
        HostedFormKey.create!(
          issuer: agency.issuer,
          role:,
          **PARTS.to_h { |part, column| [column, SealedEnvelope.public_jwk(parts[part])] },
        )
      end
    end
  end

  def validate_current
    return if keys['current'].present?

    errors.add(:current, 'is required', type: :blank)
  end

  # The private half should never have left the agency. Saying so beats quietly dropping it.
  def validate_public
    return if jwks.none? { |_role, jwk| jwk.respond_to?(:key?) && jwk.key?('d') }

    errors.add(
      :keys, 'include a private key, which should never be sent here', type: :private_key
    )
  end

  def validate_points
    jwks.each do |role, jwk|
      SealedEnvelope.public_key(jwk)
    rescue SealedEnvelope::InvalidKeyError
      errors.add(role.to_sym, 'needs two P-256 public keys, seal and sign', type: :invalid)
    end
  end

  # NIST SP 800-57 Part 1 §5.2: one key, one purpose. And a spare that is the same key isn't one.
  def validate_different
    return if jwks.uniq { |_role, jwk| jwk.values_at('x', 'y') }.size == jwks.size

    errors.add(:keys, 'must all be different', type: :repeated)
  end

  # @return [Array] every [role, JWK] that was sent or should have been
  def jwks
    keys.flat_map do |role, parts|
      PARTS.keys.map { |part| [role, parts[part]] }
    end
  end

  def failed?
    errors.any?
  end
end
