# frozen_string_literal: true

module Pii
  # Checks only the USPS length and character rules on an address.
  class UspsStrictAddressRulesForm
    include ActiveModel::Validations
    include Pii::UspsStrictAddressRules

    attr_reader(*Pii::AddressValidator::ADDRESS_ATTRS)

    def initialize(address:)
      Pii::AddressValidator::ADDRESS_ATTRS.each do |attr|
        instance_variable_set("@#{attr}", address[attr])
      end
    end
  end
end
