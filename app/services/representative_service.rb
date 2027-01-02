# frozen_string_literal: true

# A service where a person can have a representative. It is registered in representative_services,
# which has the service's issuer and what each scope lets a representative do, in each language.
class RepresentativeService
  # @return [Array<RepresentativeService>] the services a representative can choose from
  def self.all
    ServiceProvider.active.where(issuer: registrations.keys).includes(:agency)
      .map { |service_provider| new(service_provider) }
      .sort_by(&:name)
  end

  # @return [RepresentativeService, nil]
  def self.find(issuer)
    service_provider = ServiceProvider.find_by(issuer:) if registrations.key?(issuer)
    new(service_provider) if service_provider
  end

  # None while representatives are turned off, so nothing can use a grant then.
  def self.registrations
    return {} if !IdentityConfig.store.representatives_enabled

    IdentityConfig.store.representative_services
  end

  delegate :issuer, to: :service_provider

  def initialize(service_provider)
    @service_provider = service_provider
  end

  def name
    service_provider.display_name
  end

  # @return [Array<String>]
  def scopes
    descriptions.keys
  end

  # @return [String] what a scope lets a representative do, in the current language or in English
  def description(scope)
    descriptions.dig(scope, I18n.locale.to_s) || descriptions.dig(scope, 'en')
  end

  private

  attr_reader :service_provider

  def descriptions
    self.class.registrations.fetch(issuer)
  end
end
