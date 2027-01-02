# frozen_string_literal: true

require 'saml_idp/metadata_builder'

# The metadata file at the address without a year. The saml_idp gem writes one signing certificate,
# no logout address and no dates, so this writes the document itself and keeps the gem's signing.
# The order of the elements is set by the SAML metadata schema.
class SamlMetadataBuilder < SamlIdp::MetadataBuilder
  LOGIN_AND_LOGOUT_BINDINGS = %w[
    urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST
    urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect
  ].freeze

  # @param endpoint [SamlEndpoint] the year that signs, and whose addresses are in the file
  # @param certificates [Array<String>] PEM certificates to list, the one in use first
  # @param cache_duration [ActiveSupport::Duration]
  def initialize(endpoint:, certificates:, cache_duration:)
    config = SamlIdp.config.dup
    config.single_service_post_location += endpoint.year
    config.single_logout_service_post_location += endpoint.year

    super(config, endpoint.x509_certificate, endpoint.secret_key)

    @listed_certificates = certificates.map { |pem| OpenSSL::X509::Certificate.new(pem) }
    @valid_until = OpenSSL::X509::Certificate.new(endpoint.x509_certificate).not_after
    @cache_duration = cache_duration
  end

  def fresh
    builder = Builder::XmlMarkup.new
    generated_reference_id do
      builder.EntityDescriptor(**entity_attributes) do |entity|
        sign entity
        build_idp_descriptor entity
        build_attribute_authority_descriptor entity
        build_organization entity
        build_contact entity
      end
    end
  end
  alias_method :raw, :fresh

  private

  attr_reader :listed_certificates, :valid_until, :cache_duration

  def entity_attributes
    {
      ID: reference_string,
      xmlns: Saml::XML::Namespaces::METADATA,
      'xmlns:saml': Saml::XML::Namespaces::ASSERTION,
      'xmlns:ds': Saml::XML::Namespaces::SIGNATURE,
      entityID: entity_id,
      validUntil: valid_until.utc.iso8601,
      cacheDuration: cache_duration.iso8601,
    }
  end

  def build_idp_descriptor(entity)
    entity.IDPSSODescriptor protocolSupportEnumeration: protocol_enumeration do |descriptor|
      build_key_descriptor descriptor
      build_services descriptor, :SingleLogoutService, single_logout_service_post_location
      build_name_id_formats descriptor
      build_services descriptor, :SingleSignOnService, single_service_post_location
      build_attribute descriptor
    end
  end

  def build_attribute_authority_descriptor(entity)
    entity.AttributeAuthorityDescriptor(
      protocolSupportEnumeration: protocol_enumeration,
    ) do |descriptor|
      build_key_descriptor descriptor
      build_organization descriptor
      build_contact descriptor
      descriptor.AttributeService(
        Binding: 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect',
        Location: attribute_service_location,
      )
      build_name_id_formats descriptor
      build_attribute descriptor
    end
  end

  def build_services(descriptor, name, location)
    LOGIN_AND_LOGOUT_BINDINGS.each do |binding|
      descriptor.tag! name, Binding: binding, Location: location
    end
  end

  def build_key_descriptor(descriptor)
    listed_certificates.each do |certificate|
      descriptor.KeyDescriptor use: 'signing' do |key_descriptor|
        key_descriptor.KeyInfo xmlns: Saml::XML::Namespaces::SIGNATURE do |key_info|
          key_info.X509Data do |x509|
            x509.X509Certificate Base64.strict_encode64(certificate.to_der)
          end
        end
      end
    end
  end
end
