# frozen_string_literal: true

# An agency's system that is registered to send sealed messages to people's phones.
class AgencyMessageSender
  # @return [Array<AgencyMessageSender>] the senders a person can turn on: those of the agencies
  #   they have signed in to and haven't disconnected from
  def self.for_user(user)
    agency_ids = user.identities.not_deleted.joins(:service_provider_record)
      .select('service_providers.agency_id')

    ServiceProvider.active.includes(:agency)
      .where(issuer: registrations.keys, agency_id: agency_ids)
      .map { |service_provider| new(service_provider) }
      .sort_by(&:name)
  end

  def self.registrations
    IdentityConfig.store.agency_messages_senders
  end

  delegate :issuer, to: :service_provider

  def initialize(service_provider)
    @service_provider = service_provider
  end

  def name
    service_provider.agency_name
  end

  # @return [Hash] the public key that checks the agency's signature on a message
  def key
    SealedEnvelope.public_jwk(registration['key'])
  end

  private

  attr_reader :service_provider

  def registration
    self.class.registrations.fetch(issuer)
  end
end
