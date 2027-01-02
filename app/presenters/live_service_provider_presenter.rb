# frozen_string_literal: true

# The settings of a service provider that partners can change in the portal, as this environment
# uses them. Settings that only Login.gov staff manage, such as agreement dates, are left out.
class LiveServiceProviderPresenter
  SETTINGS = %i[
    acs_url
    active
    agency_id
    allow_prompt_login
    assertion_consumer_logout_service_url
    attribute_bundle
    block_encryption
    default_aal
    email_nameid_format_allowed
    failure_to_proof_url
    friendly_name
    help_text
    ial
    issuer
    pkce
    post_idv_follow_up_url
    push_notification_url
    redirect_uris
    return_to_sp_url
    signed_response_message_requested
    sp_initiated_login_url
  ].freeze

  def initialize(service_provider)
    @service_provider = service_provider
  end

  def as_json(*)
    service_provider.as_json(only: SETTINGS).merge(
      # Certificates can be stored as the name of a file, so send what sign-in uses
      'certs' => service_provider.ssl_certs.map(&:to_pem),
      'updated_at' => service_provider.updated_at&.iso8601,
    )
  end

  private

  attr_reader :service_provider
end
