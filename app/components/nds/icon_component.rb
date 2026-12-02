# frozen_string_literal: true

module NDS
  # Renders NDS icons from identity-design-system's icon catalog
  # (dist/assets/img/nds-icons). idp keeps no icon artwork of its own.
  #
  # Icons are looked up in the design system's catalog by key and size. Output
  # follows the design system's documented markup:
  #
  # - Sprite form (preferred): the catalog asset is in nds-icons/symbols.svg.
  #     <svg class="usa-icon" aria-hidden="true" focusable="false">
  #       <use href=".../nds-icons/symbols.svg#lock"></use>
  #     </svg>
  # - Single-color assets not in the sprite: the design system's mask form sets
  #   --nds-icon-source in a style attribute, which idp's CSP blocks. Instead, the
  #   design system's library SVG is inlined with its ink replaced by
  #   currentColor, so it paints like the mask form (inherits text color).
  # - Multicolor assets (catalog ink: null) render as <img>, per the design system.
  #
  # Sizing comes from the design system's CSS (.usa-icon and its component
  # contexts); width/height attributes are only a fallback.
  class IconComponent < BaseComponent
    ICON_ROOT = Rails.root.join(
      'node_modules/@18f/identity-design-system/dist/assets/img/nds-icons',
    ).freeze
    ASSET_PREFIX = 'nds-icons'

    CATALOG = JSON.parse(ICON_ROOT.join('library/catalog.json').read)['icons']
      .index_by { |entry| entry['key'] }.freeze
    SPRITE_IDS = ICON_ROOT.join('symbols.svg').read
      .scan(/<symbol\b[^>]*\bid="([^"]+)"/).flatten.to_set.freeze

    # idp icon names that differ from the design system's catalog keys.
    ALIASES = {
      add: :plus,
      check: :checkmark,
      content_copy: :copy,
      ellipsis: :ellipse,
      expand_more: :chevron_down,
      file_download: :download,
      launch: :external_link,
      loop: :refresh,
      question: :question_circle,
      visibility: :visible_show,
      visibility_off: :not_visible_hide,
    }.freeze

    attr_reader :icon, :label, :size, :tag_options

    validate :icon_in_catalog
    validate :size_is_supported

    def initialize(icon:, size: 24, label: nil, **tag_options)
      symbol = icon&.to_sym
      @icon = ALIASES.fetch(symbol, symbol)
      @size = size.to_i
      @label = label.presence
      @tag_options = tag_options
    end

    def call
      if multicolor?
        tag.img(**img_options)
      elsif SPRITE_IDS.include?(asset)
        tag.svg(**svg_options) { tag.use(href: "#{asset_url('symbols.svg')}##{asset}") }
      else
        view_box, markup = self.class.inline_svg(asset, ink)
        tag.svg(**svg_options, viewBox: view_box) { helpers.raw(markup) }
      end
    end

    # [viewBox, inner markup] of a design-system library SVG, with its ink color
    # swapped for currentColor. The source viewBox is kept because equivalent
    # sizes share one master drawing.
    def self.inline_svg(asset, ink)
      (@inline_svg ||= {})[[asset, ink]] ||= begin
        content = ICON_ROOT.join('library', "#{asset}.svg").read
        open_tag, inner = content.match(/(<svg\b[^>]*>)(.*)<\/svg>/im)&.captures ||
                          raise(ArgumentError, "Invalid SVG: #{asset}")
        view_box = open_tag[/\bviewBox="([^"]+)"/, 1]
        [view_box,
         inner.gsub(/(fill|stroke)="#{Regexp.escape(ink)}"/i, '\\1="currentColor"')].freeze
      end
    end

    private

    def catalog_key
      icon.to_s.tr('_', '-')
    end

    def entry
      CATALOG[catalog_key]
    end

    def variant
      return @variant if defined?(@variant)

      @variant = entry&.fetch('variants')&.find do |candidate|
        candidate['size'] == size && candidate['background'] == 'light'
      end
    end

    def asset
      variant.fetch('asset')
    end

    def ink
      variant['ink']
    end

    def multicolor?
      ink.nil?
    end

    def asset_url(path)
      helpers.asset_path("#{ASSET_PREFIX}/#{path}", host: asset_host)
    end

    # Same-origin asset URLs, matching ::IconComponent, so <use> references
    # resolve without cross-origin restrictions.
    def asset_host
      if Rails.env.production?
        IdentityConfig.store.domain_name
      elsif helpers.request
        helpers.request.base_url
      end
    end

    def svg_options
      tag_options.merge(
        class: helpers.class_names('usa-icon', tag_options[:class]),
        width: size,
        height: size,
        focusable: false,
        **a11y_options,
      )
    end

    def img_options
      tag_options.merge(
        src: asset_url("library/#{asset}.svg"),
        class: helpers.class_names('usa-icon', tag_options[:class]),
        width: size,
        height: size,
        alt: label.to_s,
      )
    end

    def a11y_options
      if label
        { role: 'img', 'aria-label': label, 'aria-hidden': nil }
      else
        { 'aria-hidden': true, role: nil, 'aria-label': nil }
      end
    end

    def icon_in_catalog
      return if entry

      errors.add(:icon, :inclusion, message: "`#{icon}` is not in the design system icon catalog")
    end

    def size_is_supported
      return if entry.nil? || variant

      errors.add(
        :size,
        :unsupported,
        message: "`size` #{size} is not available for #{icon} in the design system icon catalog",
      )
    end
  end
end
