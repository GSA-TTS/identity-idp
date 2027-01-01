# frozen_string_literal: true

module Pii
  # The extra address rules USPS needs (length and characters), without the presence and format
  # checks in Pii::AddressValidator. Pathways that send an address to USPS add these.
  module UspsStrictAddressRules
    extend ActiveSupport::Concern

    included do
      validates :address1, :address2, :city, length: { maximum: 255 }
      validates_with Idv::TransliterableValidator,
                     fields: [:city],
                     reject_chars: /[^A-Za-z\-' ]/,
                     message: ->(invalid_chars) do
                       "has invalid characters (#{invalid_chars.join(', ')})"
                     end
      validates_with Idv::TransliterableValidator,
                     fields: [:address1, :address2],
                     reject_chars: /[^A-Za-z0-9\-' .\/#]/,
                     message: ->(invalid_chars) do
                       "has invalid characters (#{invalid_chars.join(', ')})"
                     end
    end
  end
end
