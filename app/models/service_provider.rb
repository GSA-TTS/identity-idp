# frozen_string_literal: true

require 'fingerprinter'
require 'identity_validations'

class ServiceProvider < ApplicationRecord
  belongs_to :agency

  # rubocop:disable Rails/HasManyOrHasOneDependent
  # In order to preserve unique user UUIDs, we do not want to destroy Identity records
  # when we destroy a ServiceProvider
  has_many :identities, inverse_of: :service_provider_record,
                        foreign_key: 'service_provider',
                        primary_key: 'issuer',
                        class_name: 'ServiceProviderIdentity'
  # rubocop:enable Rails/HasManyOrHasOneDependent
  has_many :in_person_enrollments,
           inverse_of: :service_provider,
           foreign_key: 'issuer',
           primary_key: 'issuer',
           dependent: :destroy

  has_one :integration,
          inverse_of: :service_provider,
          foreign_key: 'issuer',
          primary_key: 'issuer',
          class_name: 'Agreements::Integration',
          dependent: nil

  has_many :sts_resources,
           inverse_of: :service_provider,
           foreign_key: 'issuer',
           primary_key: 'issuer',
           dependent: :destroy

  include IssuerMethods
  # Do not define validations in this model
  # See https://github.com/18F/identity_validations
  include IdentityValidations::ServiceProviderValidation

  scope(:active, -> { where(active: true) })
  scope(
    :with_push_notification_urls,
    -> {
      where.not(push_notification_url: nil)
        .where.not(push_notification_url: '')
        .where(active: true)
    },
  )

  IAA_INTERNAL = 'LGINTERNAL'

  # Scopes that name a person's data or delegation on their behalf; never a machine scope.
  CLIENT_CREDENTIALS_RESERVED_SCOPES = (
    OpenidConnectAttributeScoper::VALID_SCOPES + [TokenExchange::Constants::SCOPE]
  ).to_set.freeze

  scope(:internal, -> { where(iaa: IAA_INTERNAL) })
  scope(:external, -> { where.not(iaa: IAA_INTERNAL).or(where(iaa: nil)) })

  def metadata
    attributes.symbolize_keys.merge(certs: ssl_certs)
  end

  # @return [Array<OpenSSL::X509::Certificate>]
  def ssl_certs
    @ssl_certs ||= Array(certs).select(&:present?).map do |cert|
      cert_content = load_cert(cert)
      OpenSSL::X509::Certificate.new(cert_content) if cert_content
    end.compact
  end

  def encrypt_responses?
    block_encryption != 'none'
  end

  def skip_encryption_allowed
    config = IdentityConfig.store.skip_encryption_allowed_list
    return false if config.blank?

    @allowed_list ||= config
    @allowed_list.include? issuer
  end

  def identity_proofing_allowed?
    ial.present? && ial >= 2
  end

  def ialmax_allowed?
    IdentityConfig.store.allowed_ialmax_providers.include?(issuer)
  end

  # Whether this service provider's page may request the person's site key: listed for it, and
  # listed for key binding, because the key is released sealed to the page's DPoP key.
  def site_key_allowed?
    IdentityConfig.store.site_key_allowed_issuers.include?(issuer) && dpop_required?
  end

  def attempts_api_enabled?
    IdentityConfig.store.attempts_api_enabled && attempts_config.present?
  end

  def attempts_public_key
    if attempts_config.present? && attempts_config['keys'].present?
      OpenSSL::PKey::RSA.new(attempts_config['keys'].first)
    else
      ssl_certs.first.public_key
    end
  end

  def token_exchange_actor?
    IdentityConfig.store.token_exchange_allowed_actor_issuers.include?(issuer)
  end

  # Whether this client may get a machine access token with the client_credentials grant: the
  # pilot is on, the client is listed for it, and it is an active client that authenticates with a
  # private key JWT. A public (PKCE-only) client holds no key, so it can never use the grant.
  def client_credentials_allowed?
    IdentityConfig.store.feature_client_credentials_enabled &&
      client_credentials_config.present? &&
      active? &&
      pkce != true &&
      ssl_certs.present? &&
      client_credentials_scopes.present? &&
      client_credentials_audiences.present?
  end

  # The scopes a machine token for this client may carry; a request may narrow them, never widen.
  # A scope that names a person's data (`email`, `profile`, ...) or delegation (`token_exchange`)
  # is never a machine scope, so it is dropped even when listed: a machine token says what a system
  # may call, and never carries or implies anything about a person.
  # @return [Array<String>]
  def client_credentials_scopes
    Array(client_credentials_config&.fetch('scopes', nil))
      .map(&:to_s)
      .select { |scope| scope.match?(ClientCredentials::Constants::SCOPE_TOKEN_PATTERN) }
      .reject { |scope| CLIENT_CREDENTIALS_RESERVED_SCOPES.include?(scope) }
      .uniq
  end

  # The audiences (resource servers) a machine token for this client may name in `aud`.
  # @return [Array<String>]
  def client_credentials_audiences
    Array(client_credentials_config&.fetch('audiences', nil)).map(&:to_s).compact_blank.uniq
  end

  def dpop_required?
    pkce == true && IdentityConfig.store.dpop_required_issuers.include?(issuer)
  end

  def userinfo_encrypted_response?
    IdentityConfig.store.userinfo_encryption_allowed_issuers.include?(issuer)
  end

  def id_token_encrypted_response?
    IdentityConfig.store.id_token_encryption_allowed_issuers.include?(issuer)
  end

  def create_prompt_allowed?
    IdentityConfig.store.allowed_create_prompt_providers.include?(issuer)
  end

  def idv_stepdown_allowed?
    IdentityConfig.store.idv_resolution_stepdown_allowed_issuer.include?(issuer)
  end

  def logo_url
    LogoUrl.new(logo, remote_logo_key).url
  end

  def logo_is_email_compatible?
    logo_url.end_with?('.png')
  end

  def receives_client_id_in_risc?
    IdentityConfig
      .store
      .allowed_client_id_in_risc_service_providers.include?(issuer)
  end

  def display_name
    friendly_name || agency&.name || issuer
  end

  def agency_name
    agency&.name
  end

  private

  def client_credentials_config
    config = IdentityConfig.store.client_credentials_clients.find do |entry|
      entry.is_a?(Hash) && entry['issuer'] == issuer
    end
    config if config.is_a?(Hash)
  end

  def attempts_config
    IdentityConfig.store.allowed_attempts_providers.find do |config|
      config['issuer'] == issuer
    end
  end

  # @return [String,nil]
  def load_cert(cert)
    if cert.include?('-----BEGIN CERTIFICATE-----')
      cert
    elsif (cert_file = Rails.root.join('certs', 'sp', "#{cert}.crt")) && File.exist?(cert_file)
      File.read(cert_file)
    end
  end
end
