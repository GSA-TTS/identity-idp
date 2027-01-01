# frozen_string_literal: true

# Who may call an endpoint for agencies, and for which agency.
#
# An agency's own system calls with a machine access token (docs/machine-clients.md) that has the
# `forms` scope, and can only reach what belongs to the client that the token names. The Partner
# Portal calls with the token it already pushes service providers with, and names the agency whose
# staff are signed in to it. Neither one gives anybody a way to read what is sealed.
module HostedFormsAgencyConcern
  extend ActiveSupport::Concern
  include HostedFormsConcern

  SCOPE = 'forms'

  included do
    prepend_before_action :skip_session_load
    prepend_before_action :skip_session_expiration
    skip_before_action :verify_authenticity_token
    before_action :authenticate_agency
    before_action :limit_agency_requests
  end

  private

  attr_reader :agency

  def authenticate_agency
    if partner_portal_request?
      return head(:unauthorized) if !partner_portal_token_valid?

      @agency = ::HostedForms::Agency.find(params[:issuer])
      render_error('unknown_issuer', :not_found) if agency.nil?
    else
      client = machine_client
      @agency = ::HostedForms::Agency.find(client.issuer) if client
      render_invalid_token if agency.nil?
    end
  end

  # Agencies write, publish and retire forms and change their keys in the Partner Portal, where
  # each change is tied to a member of staff.
  def require_partner_portal
    render_error('partner_portal_only', :forbidden) if !partner_portal_request?
  end

  def limit_agency_requests
    return if !over_limit?(
      "agency-api:#{agency.issuer}",
      max_requests: IdentityConfig.store.hosted_forms_agency_requests_per_minute,
    )

    render_error('rate_limited', :too_many_requests)
  end

  def partner_portal_request?
    request.headers['X-LOGIN-DASHBOARD-TOKEN'].present?
  end

  def partner_portal_token_valid?
    expected = IdentityConfig.store.dashboard_api_token
    expected.present? && ActiveSupport::SecurityUtils.secure_compare(
      request.headers['X-LOGIN-DASHBOARD-TOKEN'], expected
    )
  end

  def machine_client
    scheme, token = request.authorization.to_s.split(' ', 2)
    return if !scheme.to_s.casecmp?('Bearer') || token.blank?

    ClientCredentials::AccessTokenVerifier.verify(token, audience: api_agency_url, scope: SCOPE)
  end

  # What a machine token has to name as its audience: where these endpoints are.
  def api_agency_url
    URI.join(root_url(locale: nil), '/api/agency').to_s
  end

  # RFC 6750 §3
  def render_invalid_token
    response.set_header('WWW-Authenticate', %(Bearer error="invalid_token", scope="#{SCOPE}"))
    render_error('invalid_token', :unauthorized)
  end

  def via
    partner_portal_request? ? 'partner_portal' : 'machine_client'
  end

  def find_submission(uuid)
    submission = agency.submissions.find_by(uuid: uuid.to_s)
    render_error('not_found', :not_found) if submission.nil?
    submission
  end
end
