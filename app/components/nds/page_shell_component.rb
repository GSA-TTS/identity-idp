# frozen_string_literal: true

module NDS
  # Net-new NDS page shell (renders only in the nds layout). Emits the
  # .auth-page / .auth-page__* class contract with align/density/surface/width
  # modifiers.
  #
  # CRITICAL: the [data-nds-page-transition] attribute goes on the .auth-page
  # element (the view-transition rules use > combinators requiring it as the
  # direct parent; on <body> it is a silent no-op).
  class PageShellComponent < BaseComponent
    MODIFIERS = {
      align: %w[mobile-start start stretch],
      density: %w[fullscreen mobile-compact spacious],
      surface: %w[overlay],
      width: %w[form wide],
    }.freeze

    renders_one :chrome
    renders_one :footer
    renders_one :body

    attr_reader :page_class, :density, :align, :surface, :width, :hide_chrome, :hide_footer,
                :main_tag, :transition

    MODIFIERS.each do |name, values|
      validates name, inclusion: { in: values }, allow_nil: true
    end

    def initialize(
      page_class: nil,
      width: nil,
      density: nil,
      align: nil,
      surface: nil,
      main_tag: :main,
      transition: true,
      hide_chrome: false,
      hide_footer: false
    )
      @page_class = page_class.to_s.squish
      @width = normalize(width)
      @density = normalize(density)
      @align = normalize(align)
      @surface = normalize(surface)
      @main_tag = main_tag
      @transition = transition
      @hide_chrome = hide_chrome
      @hide_footer = hide_footer
    end

    def body_class
      [
        'site',
        'auth-page',
        page_class.presence,
        *modifier_classes,
      ].compact.join(' ')
    end

    # Product Flows pads desktop page content 80px top and bottom (content frame
    # py-80, centered); the design system's .auth-page__main pads 96px. The DS
    # offers no density for 80px and its component rule outranks padding
    # utilities, but it sets only margin-inline on the main, so
    # tablet:margin-y-neg-2 pulls the main's padding box 16px out on both
    # ends: content then sits 80px from the top chrome and footer. Skipped
    # for the fullscreen density, which has no padding to offset.
    def main_options
      {
        class: ['auth-page__main', ('tablet:margin-y-neg-2' unless density == 'fullscreen')]
          .compact.join(' '),
        id: ('main-content' if main_tag.to_sym == :main),
      }
    end

    private

    def normalize(value)
      value.to_s.dasherize.presence
    end

    def modifier_classes
      MODIFIERS.keys.filter_map do |name|
        value = public_send(name)
        "auth-page--#{name}-#{value}" if value
      end
    end
  end
end
