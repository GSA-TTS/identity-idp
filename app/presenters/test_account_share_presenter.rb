# frozen_string_literal: true

class TestAccountSharePresenter
  def initialize(test_account:, service_provider:, requested_attributes:, email:)
    @identity = test_account.identity
    @service_provider = service_provider
    @requested_attributes = requested_attributes.map(&:to_sym)
    @email = email
  end

  def sp_name
    @service_provider.friendly_name
  end

  # @return [Array<Array(String, String)>] label and value of each thing the agency will get
  def rows
    values.filter_map do |attribute, value|
      [I18n.t("help_text.requested_attributes.#{attribute}"), value] if value.present?
    end
  end

  private

  attr_reader :identity, :requested_attributes, :email

  def values
    {
      email:,
      full_name: (pii_name if requested?(:given_name, :family_name)),
      address: (pii_address if requested?(:address)),
      phone: (identity.pii.phone if requested?(:phone)),
      birthdate: (identity.pii.dob if requested?(:birthdate)),
      number_label => (number if requested?(:social_security_number)),
    }
  end

  def requested?(*attributes)
    requested_attributes.intersect?(attributes)
  end

  def number_label
    identity.itin? ? :individual_taxpayer_identification_number : :social_security_number
  end

  def number
    SsnFormatter.format(identity.pii.ssn)
  end

  def pii_name
    [identity.pii.first_name, identity.pii.last_name].join(' ')
  end

  def pii_address
    pii = identity.pii
    [pii.address1, pii.address2, "#{pii.city}, #{pii.state} #{pii.zipcode}"].compact.join(', ')
  end
end
