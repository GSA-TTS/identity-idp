# frozen_string_literal: true

module Pii
  module UspsStrictAddressValidator
    extend ActiveSupport::Concern
    include Pii::AddressValidator
    include Pii::UspsStrictAddressRules
  end
end
