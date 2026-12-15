# frozen_string_literal: true

module NDS
  # Inlines a small decorative SVG asset (logo, flag) so it paints with the page
  # instead of appearing after a separate image request.
  class InlineSvgComponent < BaseComponent
    attr_reader :asset, :tag_options

    def initialize(asset:, **tag_options)
      @asset = asset
      @tag_options = tag_options
    end

    def call
      view_box, markup = self.class.source(asset)
      tag.svg(
        xmlns: 'http://www.w3.org/2000/svg',
        viewBox: view_box,
        focusable: false,
        'aria-hidden': true,
        **tag_options,
      ) { helpers.raw(markup) }
    end

    # [viewBox, inner markup] of an asset on the asset load path.
    def self.source(asset)
      (@source ||= {})[asset] ||= begin
        content = Rails.application.assets.load_path.find(asset)&.content ||
                  raise(ArgumentError, "Unknown asset: #{asset}")
        open_tag, inner = content.match(/(<svg\b[^>]*>)(.*)<\/svg>/m)&.captures ||
                          raise(ArgumentError, "Invalid SVG: #{asset}")
        [open_tag[/\bviewBox="([^"]+)"/, 1], inner].freeze
      end
    end
  end
end
