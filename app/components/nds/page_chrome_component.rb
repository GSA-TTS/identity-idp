# frozen_string_literal: true

module NDS
  # Net-new NDS top chrome (renders only in the nds layout). Emits the gov
  # banner and logo banner inside .auth-page__top-chrome, plus an optional
  # progress slot.
  #
  # NOTE (idp gap, flagged): idp has no dedicated official-banner component and
  # no route-map progress helper, so this reuses idp's existing shared/banner
  # partial and exposes progress only as an explicit slot (no auto-progress).
  # Revisit when the NDS progress/step-indicator lands.
  #
  # On service-provider-initiated pages, pass agency_logo_url and
  # agency_name (its alt text) to co-brand the header: the Login.gov logo,
  # a 1px rule, then the partner's 24px seal (DS .auth-page__logo-banner-agency).
  class PageChromeComponent < BaseComponent
    renders_one :trailing
    renders_one :progress

    attr_reader :hide_logo, :hide_banner, :agency_name, :agency_logo_url, :auth_entry

    # auth_entry: the page is an NDS::AuthEntryComponent page, where this chrome only shows on
    # mobile (the DS hides it on desktop) and its logo stands in for the auth-entry logo.
    def initialize(
      hide_logo: false,
      hide_banner: false,
      agency_name: nil,
      agency_logo_url: nil,
      auth_entry: false
    )
      @hide_logo = hide_logo
      @hide_banner = hide_banner
      @agency_name = agency_name
      @agency_logo_url = agency_logo_url
      @auth_entry = auth_entry
    end

    # Product Flows draws the mobile sign-in logo (919:13986) as the 148 x 20 wordmark in a
    # 153 x 24 frame; the DS chrome logo is 24px tall (178px wide). On auth-entry pages the logo
    # uses the DS auth-entry logo image (20px tall, the size Figma draws), and padding-y-2px keeps
    # the 24px logo row, so everything below stays where it was.
    def logo_link_class
      ['auth-page__logo-banner-link', ('padding-y-2px' if auth_entry)].compact.join(' ')
    end

    def logo_image_class
      auth_entry ? 'auth-entry__logo-image' : 'auth-page__logo-banner-image'
    end

    # The seal is a meaningful image whose alt names the partner, so it needs both a logo
    # and a name; without a name it is skipped rather than rendered with an empty alt.
    def agency?
      agency_logo_url.present? && agency_name.present?
    end
  end
end
