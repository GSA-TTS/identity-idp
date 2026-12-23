# frozen_string_literal: true

module NDS
  # Net-new NDS auth-entry scaffold (nds bucket only). Two-column sign-in/
  # create-account entry wrapper: marketing aside + card holding the form
  # content. Unprefixed classes (auth-entry*). Product Flows has no decorative
  # blur shapes, so the DS auth-entry__blurs layer is not rendered.
  class AuthEntryComponent < BaseComponent
    # An alert drawn above the card, in the card's column. Pass a DS alert (AlertComponent).
    # Page flashes render there too, so no alert renders inside the card.
    renders_one :alert

    attr_reader :centered_card

    # @param [Boolean] centered_card DS single-action card: a minimum height with the content
    #   centered, for cards with an intro and one action but no form fields.
    def initialize(centered_card: false)
      @centered_card = centered_card
    end

    def flash_component
      @flash_component ||= FlashComponent.new(flash: helpers.flash)
    end

    def alerts?
      alert? || flash_component.alerts.any?
    end

    def card_class
      ['auth-entry__card', ('auth-entry__card--centered' if centered_card)].compact.join(' ')
    end

    # Auth-entry cards show the agency seal themselves, so this tells the NDS
    # layout to leave the agency out of the top chrome (Figma shows only the
    # Login.gov logo above the card on mobile, where that chrome is visible).
    def before_render
      super
      helpers.content_for(:nds_auth_entry, 'true')
      helpers.content_for(:form_page_flash, 'true')
      helpers.content_for(:skip_layout_flash, 'true')
    end
  end
end
