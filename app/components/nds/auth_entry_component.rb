# frozen_string_literal: true

module NDS
  # Net-new NDS auth-entry scaffold (nds bucket only). Two-column sign-in/
  # create-account entry wrapper: marketing aside + card holding the form
  # content. Unprefixed classes (auth-entry*). Product Flows has no decorative
  # blur shapes, so the DS auth-entry__blurs layer is not rendered.
  class AuthEntryComponent < BaseComponent
    # An alert drawn above the card, in the card's column (e.g. the sign-in flashes Product Flows
    # shows there). Pass a DS alert (AlertComponent).
    renders_one :alert

    attr_reader :marketing_centered

    # marketing_centered: vertically center the marketing column against the
    # card (DS `flex-align-self-center`), as on the create-account entry. The
    # DS default top-aligns it, as on sign-in.
    def initialize(marketing_centered: false)
      @marketing_centered = marketing_centered
    end

    # The sign-in offsets in the template (919:13986 / 919:14009) apply to the top-aligned layout
    # only; the centered create-account layout (499:4105) keeps the DS spacing, and its card sits
    # 16px lower than the page shell's 80px start, as in Figma.
    def root_class
      ['auth-entry',
       marketing_centered ? 'tablet:margin-top-2' : 'margin-top-neg-2 tablet:margin-top-0']
        .join(' ')
    end

    def logo_class
      ['auth-entry__logo',
       ('margin-top-2 margin-bottom-1' unless marketing_centered)].compact.join(' ')
    end

    # The top-aligned (sign-in) column takes margin-top-neg-2 to sit at the Figma desktop offset
    # (see the template); the centered column needs no offset.
    def marketing_class
      ['auth-entry__marketing', marketing_centered ? 'flex-align-self-center' : 'margin-top-neg-2']
        .join(' ')
    end

    def card_content_class
      [
        ('margin-bottom-neg-1 tablet:margin-bottom-0' unless marketing_centered),
        # With an alert, the card's column is sized from its content (see the template).
        ('width-mobile-lg maxw-full' if alert?),
      ].compact.join(' ').presence
    end

    # Auth-entry cards show the agency seal themselves, so this tells the NDS
    # layout to leave the agency out of the top chrome (Figma shows only the
    # Login.gov logo above the card on mobile, where that chrome is visible).
    def before_render
      super
      helpers.content_for(:nds_auth_entry, 'true')
    end
  end
end
