# frozen_string_literal: true

class OpenidConnectUserInfoPresenter
  include Rails.application.routes.url_helpers

  attr_reader :identity

  def initialize(identity, session_accessor: nil, site_key_recipient: nil)
    @identity = identity
    @out_of_band_session_accessor = session_accessor
    @site_key_recipient = site_key_recipient
  end

  def user_info
    scoper = OpenidConnectAttributeScoper.new(identity.scope)
    info = {
      sub: uuid_from_sp_identity(identity),
      iss: root_url,
      email: identity.email_address_for_sharing.email,
      email_verified: true,
    }

    info[:all_emails] = all_emails_from_sp_identity(identity) if scoper.all_emails_requested?
    info[:locale] = web_locale if scoper.locale_requested?

    if test_account
      info.merge!(test_account_attributes(scoper))
    elsif identity_proofing_requested_for_verified_or_stepped_down_user?
      info.merge!(ial2_attributes)
      withhold_itin(info) if scoper.scopes.include?('social_security_number')
    end

    if scoper.document_images_requested? && proofing_data.document_images_shareable? &&
       resolved_authn_context_result.identity_proofing?
      info[:document_images] = document_images
      info[:document_metadata] = proofing_data.document_metadata
    end
    info.merge!(site_key_attributes) if scoper.site_key_requested? && site_key_releasable?
    info.merge!(x509_attributes) if scoper.x509_scopes_requested?
    info[:verified_at] = verified_at if scoper.verified_at_requested?
    info[:ial] = authn_context_resolver.asserted_ial_acr
    info[:aal] = requested_aal_value
    info[:auth_time] = auth_time

    scoper.filter(info)
  end

  def url_options
    {}
  end

  private

  def analytics
    @analytics ||= Analytics.new(user: identity.user, request: nil, session: {}, sp: nil)
  end

  def requested_aal_value
    if identity.requested_aal_value != authn_context_resolver.asserted_aal_acr
      analytics.asserted_aal_different_from_response_aal(
        asserted_aal_value: authn_context_resolver.asserted_aal_acr,
        client_id: identity&.service_provider_record&.issuer,
        response_aal_value: identity.requested_aal_value,
      )
    end

    identity.requested_aal_value
  end

  def uuid_from_sp_identity(identity)
    AgencyIdentityLinker.new(identity).link_identity.uuid
  end

  def all_emails_from_sp_identity(identity)
    identity.user.confirmed_email_addresses.map(&:email)
  end

  def web_locale
    out_of_band_session_accessor.load_web_locale
  end

  def ial2_attributes
    {
      given_name: stringify_attr(ial2_data.first_name),
      family_name: stringify_attr(ial2_data.last_name),
      birthdate: dob,
      social_security_number: stringify_attr(ial2_data.ssn),
      address:,
      phone:,
      phone_verified: ial2_data.phone_verified,
    }.merge(stepdown_attr)
  end

  def test_account
    identity.user&.test_account
  end

  # Always says it is a test. The made-up person is left out once the account has ended, or if the
  # service provider asked only for authentication.
  def test_account_attributes(scoper)
    return { test_account: true } unless test_identity_releasable?

    person = ial2_attributes
    test_identity = {
      id: test_identity_record.key,
      number_type: test_identity_record.number_type,
    }
    if test_identity_record.itin?
      itin = person.delete(:social_security_number)
      test_identity[:itin] = itin if scoper.scopes.include?('social_security_number')
    end
    person.merge(test_account: true, test_identity:)
  end

  def test_identity_record
    @test_identity_record ||= test_account&.identity
  end

  def test_identity_releasable?
    test_account.permitted_for?(identity.service_provider_record) &&
      (resolved_authn_context_result.identity_proofing? || resolved_authn_context_result.ialmax?)
  end

  # An ITIN is stored in the SSN attribute but is not a Social Security number, so it is
  # never released in the social_security_number claim.
  def withhold_itin(info)
    return unless active_profile&.itin?

    info.delete(:social_security_number)
    analytics.sp_itin_withheld(
      issuer: identity.service_provider,
      protocol: :oidc,
    )
  end

  def stepdown_attr
    proofing_data.stepdown? ? { identity_resolution: 'failed' } : {}
  end

  def x509_attributes
    {
      x509_subject: stringify_attr(x509_data.subject),
      x509_issuer: stringify_attr(x509_data.issuer),
      x509_presented: !!x509_data.presented.raw,
    }
  end

  # Only released when the SP is allow-listed and the user granted biometric
  # sharing consent on the agency handoff screen.
  def document_images
    return {} unless proofing_data.document_artifacts.present?

    proofing_data.document_artifacts.order(:image_type)
      .each_with_object({}) do |a, hash|
      hash[a.image_type.to_sym] = api_openid_connect_document_image_url(
        image_type: a.image_type,
      )
    end
  end

  def proofing_data
    @proofing_data ||= OpenidConnect::ProofingData.new(
      identity:,
      session_accessor: out_of_band_session_accessor,
    )
  end

  def phone
    return if ial2_data.phone.blank?

    Phonelib.parse(ial2_data.phone).e164
  end

  def dob
    return if ial2_data.dob.blank?
    DateParser.parse_legacy(ial2_data.dob).to_s
  end

  def address
    return nil if ial2_data.address1.blank?

    {
      formatted: formatted_address,
      street_address: street_address,
      locality: stringify_attr(ial2_data.city),
      region: stringify_attr(ial2_data.state),
      postal_code: postal_code,
    }
  end

  def formatted_address
    [
      street_address,
      "#{ial2_data.city}, #{ial2_data.state} #{postal_code}",
    ].compact.join("\n")
  end

  def postal_code
    stringify_attr(ial2_data.zipcode)&.strip&.slice(0, 5)
  end

  def street_address
    [ial2_data.address1, ial2_data.address2].compact_blank.join("\n")
  end

  def stringify_attr(attribute)
    attribute.to_s.presence
  end

  def ial2_data
    @ial2_data ||= test_identity_record&.pii || proofing_data.pii
  end

  def identity_proofing_requested_for_verified_or_stepped_down_user?
    return false unless proofing_data.available?

    resolved_authn_context_result.identity_proofing? || resolved_authn_context_result.ialmax?
  end

  def stepdown_ial2_attributes_available?
    resolved_authn_context_result.idv_stepdown_eligible? && active_profile.blank?
  end

  def resolved_authn_context_result
    authn_context_resolver.result
  end

  def authn_context_resolver
    @authn_context_resolver ||= AuthnContextResolver.new(
      user: identity.user,
      service_provider: identity&.service_provider_record,
      acr_values: identity.acr_values,
    )
  end

  def ial2_session?
    identity.ial == Idp::Constants::IAL2
  end

  def x509_data
    @x509_data ||= begin
      if x509_session?
        out_of_band_session_accessor.load_x509
      else
        X509::Attributes.new_from_hash({})
      end
    end
  end

  def x509_session?
    identity.piv_cac_enabled?
  end

  def active_profile
    identity.user&.active_profile
  end

  def verified_at
    return if identity&.service_provider_record&.ial.to_i < 2

    active_profile&.verified_at&.to_i
  end

  def auth_time
    (out_of_band_session_accessor&.authentication_event_at || Time.zone.now).to_i
  end

  def out_of_band_session_accessor
    @out_of_band_session_accessor ||= OutOfBandSessionAccessor.new(identity.rails_session_id)
  end

  def site_key_releasable?
    site_key_allowed? &&
      p256_recipient? && site_key_record.present? && site_key_private_key.present?
  end

  def site_key_allowed?
    identity.service_provider_record&.site_key_allowed? == true
  end

  def p256_recipient?
    @site_key_recipient.is_a?(OpenSSL::PKey::EC) &&
      @site_key_recipient.group.curve_name == SiteKeys::Sealer::CURVE
  end

  # The AES-256 key travels as a symmetric JWK (RFC 7518 §6.4), which the page can pass straight to
  # WebCrypto's importKey as a non-extractable key.
  def site_key_attributes
    key = Base64.urlsafe_encode64(site_key_private_key, padding: false)
    jwk = { kty: 'oct', k: key, alg: 'A256GCM' }
    {
      site_key: SiteKeys::Sealer.seal(
        jwk.to_json,
        recipient: @site_key_recipient,
        client_id: identity.service_provider,
        cty: 'jwk+json',
      ),
    }
  end

  def site_key_record
    @site_key_record = identity.user.site_key unless defined?(@site_key_record)
    @site_key_record
  end

  def site_key_private_key
    return @site_key_private_key if defined?(@site_key_private_key)

    @site_key_private_key = out_of_band_session_accessor.load_site_key(
      user: identity.user,
      analytics:,
    )
  end
end
