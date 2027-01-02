# frozen_string_literal: true

# A made-up person a TestAccount can be given. They come from the public list in
# config/test_personas.yml, described in docs/test-personas.md, and from any others in
# `test_accounts_identities`.
class TestIdentity
  # Only numbers that can't belong to anyone. The Social Security Administration never assigns a
  # number with 00 in the fourth and fifth digits, and 00 is outside the ranges the IRS publishes
  # for ITINs. The IRS's own test returns use the same rule.
  #
  # If either agency sets aside a number that doesn't fit, change this pattern, with a link to
  # where the agency says so. It is deliberately not configuration.
  NEVER_ISSUED_NUMBER = /\A\d{3}-?00-?\d{4}\z/

  # 555-0100 through 555-0199 are set aside for fictional use.
  FICTIONAL_PHONE = /\A(\+?1)?[-. (]*\d{3}[-. )]*555[-. ]*01\d{2}\z/

  REQUIRED_ATTRIBUTES = %i[first_name last_name dob address1 city state zipcode].freeze

  PUBLISHED_ATTRIBUTES = (REQUIRED_ATTRIBUTES + [:phone]).map(&:to_s).freeze

  attr_reader :key, :pii

  # @return [TestIdentity, nil] nil if there is none by that key or it isn't safe to use
  def self.find(key)
    attributes = all[key.to_s]
    return if attributes.blank?

    identity = new(key:, attributes:)
    identity if identity.usable?
  end

  def self.usable_keys
    all.keys.select { |key| find(key) }
  end

  # A published person can't be replaced by configuration, so they are the same everywhere.
  def self.all
    IdentityConfig.store.test_accounts_identities.deep_stringify_keys.merge(published)
  end

  # @return [Hash{String => Hash}]
  def self.published
    @published ||= YAML.safe_load_file(Rails.root.join('config/test_personas.yml'))
      .transform_values do |person|
        person.slice(*PUBLISHED_ATTRIBUTES).merge('ssn' => person['number'])
      end.freeze
  end

  def self.published_number?(number)
    published.values.pluck('ssn').include?(SsnFormatter.format(number))
  end

  def initialize(key:, attributes:)
    @key = key
    @pii = Pii::Attributes.new_from_hash(attributes)
    pii.phone_verified = pii.phone.present?
  end

  def usable?
    pii.ssn.to_s.match?(NEVER_ISSUED_NUMBER) &&
      (pii.phone.blank? || pii.phone.match?(FICTIONAL_PHONE)) &&
      REQUIRED_ATTRIBUTES.all? { |attribute| pii[attribute].present? }
  end

  # No Social Security number begins with 9. Every ITIN does.
  def number_type
    pii.ssn.start_with?('9') ? 'itin' : 'ssn'
  end

  def itin?
    number_type == 'itin'
  end
end
