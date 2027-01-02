# frozen_string_literal: true

module NDS
  # Renders a partner's circular seal (DS .agency-seal) at a design-system size. :hero is 100px,
  # or 80px on mobile. The alt is empty by default because the partner is usually named nearby.
  class AgencySealComponent < BaseComponent
    SIZES = [24, 48, 80, 100, 180, :hero].freeze

    attr_reader :src, :size, :alt, :tag_options

    def initialize(src:, size: 48, alt: '', **tag_options)
      raise ArgumentError, "unknown agency seal size: #{size}" unless SIZES.include?(size)

      @src = src
      @size = size
      @alt = alt
      @tag_options = tag_options
    end

    def call
      tag.span(**tag_options, class: css_class) do
        # VoiceOver on Safari announces an SVG <img> with an empty alt, so hide decorative seals.
        image_tag(
          src,
          alt:,
          class: 'agency-seal__image',
          width: pixels,
          height: pixels,
          aria: { hidden: (true if alt.blank?) },
        )
      end
    end

    private

    def css_class
      [
        'agency-seal',
        "agency-seal--#{size}",
        *tag_options[:class],
      ].compact
    end

    def pixels
      size == :hero ? 100 : size
    end
  end
end
