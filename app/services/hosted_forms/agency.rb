# frozen_string_literal: true

module HostedForms
  # An agency that collects forms, named by the client it signs people in with. The client ties its
  # forms to the same pairwise subject that the agency gets when a person signs in to it.
  class Agency
    attr_reader :service_provider

    delegate :issuer, to: :service_provider
    delegate :name, to: :agency

    # @return [Agency, nil]
    def self.find(issuer)
      return if !issuer.is_a?(String) || issuer.blank?

      service_provider = ServiceProvider.find_by(issuer:)
      return if !service_provider&.active? || service_provider.agency.nil?

      new(service_provider)
    end

    def initialize(service_provider)
      @service_provider = service_provider
    end

    # Whether Login.gov lets this agency publish forms and take new answers. One that is taken off
    # the list can still collect what people already sent it.
    def publishes?
      IdentityConfig.store.hosted_forms_allowed_issuers.include?(issuer)
    end

    def keys
      HostedFormKey.published_for(issuer)
    end

    def forms
      HostedForm.where(issuer:)
    end

    def submissions
      HostedFormSubmission.sent.where(issuer:)
    end

    # @return [String] the name this agency, and no other, knows the person by
    def subject_for(user)
      AgencyIdentityLinker.for(user:, service_provider:, skip_create: false).uuid
    end

    private

    delegate :agency, to: :service_provider
  end
end
