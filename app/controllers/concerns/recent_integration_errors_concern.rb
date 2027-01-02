# frozen_string_literal: true

module RecentIntegrationErrorsConcern
  private

  # @param [FormResponse] result A failed response with `integration_errors` in its extra attributes
  # @param [Symbol] event Where the error happened, if `integration_errors` doesn't say
  def record_recent_integration_errors(result, event: nil)
    integration_errors = result.extra[:integration_errors]

    RecentIntegrationErrors.record(
      step: event || integration_errors[:event],
      issuer: integration_errors[:request_issuer],
      integration_exists: integration_errors[:integration_exists],
      error_details: result.to_h[:error_details],
    )
  end
end
