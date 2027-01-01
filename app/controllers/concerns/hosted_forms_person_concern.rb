# frozen_string_literal: true

# What an endpoint for a person's own device checks first: the request is from a signed-in account
# that finished its second factor, and a write carries the CSRF token from the last response.
module HostedFormsPersonConcern
  extend ActiveSupport::Concern
  include HostedFormsConcern
  include Api::CsrfTokenConcern

  included do
    before_action :render_unauthorized, unless: :user_fully_authenticated?
    after_action :add_csrf_token_header_to_response

    rescue_from ActionController::InvalidAuthenticityToken do
      render_error('csrf', :unprocessable_content)
    end
  end

  private

  def render_unauthorized
    render_error('unauthorized', :unauthorized)
  end

  # Only ever the signed-in person's own.
  def find_submission(uuid)
    submission = current_user.hosted_form_submissions.find_by(uuid: uuid.to_s)
    render_error('not_found', :not_found) if submission.nil?
    submission
  end
end
