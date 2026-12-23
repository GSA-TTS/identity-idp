# frozen_string_literal: true

module NDS
  module AddressHelper
    # Formats a postal address as lines separated by <br>, skipping a blank second line.
    def nds_address_lines(address1:, city:, state:, zipcode:, address2: nil)
      safe_join([address1, address2.presence, "#{city}, #{state} #{zipcode}"].compact, tag.br)
    end
  end
end
