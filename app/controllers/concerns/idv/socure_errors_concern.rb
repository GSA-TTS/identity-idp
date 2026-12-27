# frozen_string_literal: true

module Idv
  module SocureErrorsConcern
    private

    # Without a link, no capture started. idv_socure_document_request_submitted has the API then.
    def socure_api_for_error(error_code)
      document_capture_session&.socure_api unless error_code.to_s == 'url_not_found'
    end

    def remaining_attempts
      RateLimiter.new(
        user: document_capture_session.user,
        rate_limit_type: :idv_doc_auth,
      ).remaining_count
    end

    def error_code_for(result)
      if result.errors[:unaccepted_id_type]
        :unaccepted_id_type
      elsif result.errors[:selfie_fail]
        :selfie_fail
      elsif result.errors[:unexpected_id_type]
        :unexpected_id_type
      elsif result.errors[:socure]
        result.errors.dig(:socure, :reason_codes).first
      elsif result.errors[:network]
        :network
      elsif result.errors[:pii_validation]
        :pii_validation
      elsif result.errors[:state_id_verification]
        :state_id_verification
      elsif result.errors[:passport_network]
        :passport_network
      elsif result.errors[:passport]
        :passport
      else
        # No error information available (shouldn't happen). Default
        # to :network if it does.
        :network
      end
    end
  end
end
