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

  # @param service_provider [ServiceProvider]
  # @return [AgencyMessageSender, nil] nil if it isn't registered to send messages
  def self.find(service_provider)
    new(service_provider) if registrations.key?(service_provider.issuer)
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

  # @return [String, nil] the category of one of its registered templates
  def category(template)
    registration['templates'].dig(template, 'category')
  end

  # @return [String, nil] what the app's list says about a message before it is opened, in the
  #   current language or in English
  def title(template)
    titles = registration['templates'].dig(template, 'title').to_h
    titles[I18n.locale.to_s] || titles['en']
  end

  # @param recipient [String] the identifier this agency received for a person at sign-in
  # @return [User, nil]
  def user_for(recipient)
    AgencyIdentity.find_by(agency_id: service_provider.agency_id, uuid: recipient)&.user
  end

  # @return [ActiveRecord::Relation<AgencyMessageDevice>] the phones this person lets it reach
  def devices_for(user)
    turned_on = self.class.for_user(user).any? { |sender| sender.issuer == issuer }
    turned_on ? user.agency_message_devices.where(issuer:) : AgencyMessageDevice.none
  end

  private

  attr_reader :service_provider

  def registration
    self.class.registrations.fetch(issuer)
  end
end
