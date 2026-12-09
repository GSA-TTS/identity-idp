# frozen_string_literal: true

module NDS
  # Renders a partner's seal above a page heading: the hero agency seal and, when the
  # partner has one, its agency name in Body/M Emphasis (Product Flows 180:23873). Pages that
  # already name the partner in their heading can hide the agency name.
  class HeroSealComponent < BaseComponent
    attr_reader :service_provider, :show_agency_name, :seal_options

    def initialize(service_provider:, show_agency_name: true, **seal_options)
      @service_provider = service_provider
      @show_agency_name = show_agency_name
      @seal_options = seal_options
    end

    def render?
      service_provider&.logo.present?
    end

    def call
      render NDS::StackComponent.new(align: :center, gap: 8) do
        safe_join([seal, agency_name].compact)
      end
    end

    private

    def seal
      render NDS::AgencySealComponent.new(
        src: service_provider.logo_url,
        size: :hero,
        **seal_options,
      )
    end

    def agency_name
      return unless show_agency_name

      name = service_provider.agency&.name
      return if name.blank?

      tag.div(class: 'copy copy--centered') { tag.p(name, class: 'text-body-emphasis') }
    end
  end
end
