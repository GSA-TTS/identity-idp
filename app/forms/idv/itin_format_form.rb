# frozen_string_literal: true

module Idv
  class ItinFormatForm
    include ActiveModel::Model
    include FormSsnFormatValidator

    attr_accessor :ssn

    def self.model_name
      ActiveModel::Name.new(self, nil, 'doc_auth')
    end

    def initialize(incoming_itin)
      @ssn = incoming_itin
      @updating_ssn = itin.present?
    end

    def submit(itin:)
      @itin = itin

      FormResponse.new(
        success: valid?,
        errors:,
        extra: {
          pii_like_keypaths: [
            [:ipp_current_address_matches_id],
            [:errors, :itin],
            [:error_details, :itin],
          ],
        },
      )
    end

    def updating_itin?
      @updating_itin
    end
  end
end
