# frozen_string_literal: true

module NDS
  # NDS card component. Renders in the nds layout. A card is a plain container
  # by default and becomes interactive when given a url or rendered as a button.
  # Supports a compact padding variant and an optional trailing slot. Renders
  # the card, card__inner, card__body, and card__trailing classes as the design
  # system's cards docs document them.
  class CardComponent < BaseComponent
    PADDINGS = {
      default: nil,
      compact: 'card--compact',
    }.freeze

    renders_one :trailing

    attr_reader :url, :method, :button, :padding, :tag_options

    validate :validate_action_mode

    def button? = button

    def initialize(url: nil, method: nil, button: false, padding: :default, **tag_options)
      @url = url
      @method = method
      @button = button
      @padding = padding.to_sym
      @tag_options = tag_options
    end

    def interactive?
      url.present? || button?
    end

    # A <button> only allows phrasing content, so its inner wrappers are spans
    # (the design system's "Disabled action" card); links and divs use divs (the
    # DS "Whole-card link"). The trailing slot is a span in both, as documented.
    def inner_tag
      renders_button? ? :span : :div
    end

    # button: true, or a non-GET url (rendered through button_to).
    def renders_button?
      button? || (url.present? && method.present? && method.to_sym != :get)
    end

    def css_class
      classes = ['card', PADDINGS.fetch(padding), *tag_options[:class]]
      classes << 'card--interactive' if interactive?
      classes.compact
    end

    private

    def action
      @action ||= begin
        if url
          if method && method != :get
            lambda do |**opts, &block|
              button_to(url, method:, form_class: 'card-form', **opts, &block)
            end
          else
            ->(**opts, &block) { link_to(url, **opts, &block) }
          end
        elsif button?
          ->(**opts, &block) { button_tag(**opts, &block) }
        else
          ->(**opts, &block) { content_tag(:div, **opts, &block) }
        end
      end
    end

    def wrapper_options
      options = tag_options.except(:class)
      options[:type] ||= :button if button? && !url
      options
    end

    def validate_action_mode
      if button? && url.present?
        errors.add(
          :button, :conflicts_with_url, message: 'cannot be combined with url',
                                        type: :conflicts_with_url
        )
      end
      if method.present? && url.blank?
        errors.add(:method, :missing_url, message: 'requires a url', type: :missing_url)
      end
    end
  end
end
