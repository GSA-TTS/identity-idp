# frozen_string_literal: true

# NDS A/B bucket button. A standalone component (no legacy ButtonComponent
# inheritance, so no legacy sidecar, icon or helper leaks into the NDS bucket)
# that honors the variant:/size:/icon:/icon_position: API and emits the design
# system's `.usa-button` markup. Rendered by ButtonComponent (the caller-facing
# entry point, including its Submit/Print/Download subclasses) when the render
# resolves to the NDS bucket, and directly by NDS-only components. Deleting
# this file + the delegation branch in ButtonComponent tears the experiment
# down cleanly.
class NDSButtonComponent < BaseComponent
  VARIANTS = {
    primary: nil,
    secondary: 'usa-button--secondary',
    tertiary: 'usa-button--tertiary',
    quaternary: 'usa-button--quaternary',
    ghost: 'usa-button--ghost',
    destructive: 'usa-button--danger',
  }.freeze

  SIZES = {
    lg: 'usa-button--lg',
    md: 'usa-button--md',
    sm: 'usa-button--sm',
  }.freeze

  attr_reader :url, :method, :icon, :icon_position, :size, :variant, :tag_options

  def initialize(
    url: nil,
    method: nil,
    icon: nil,
    icon_position: :left,
    size: :lg,
    variant: :primary,
    **tag_options
  )
    @url = url
    @method = method
    @icon = icon
    @icon_position = icon_position.to_sym
    @size = size.to_sym
    @variant = variant.to_sym
    @tag_options = tag_options
  end

  def call
    action.call(**tag_options, class: css_class) { safe_join(parts.compact) }
  end

  def css_class
    classes = [
      'usa-button',
      VARIANTS.fetch(variant),
      SIZES.fetch(size),
      *tag_options[:class],
    ].compact

    classes << 'usa-button--icon-only' if icon_only?

    classes
  end

  # Design-system icon, sized by the design system's `.usa-button > .usa-icon`.
  def icon_content
    render NDS::IconComponent.new(icon:, size: 20) if icon
  end

  def content
    original_content = super
    return original_content if original_content.blank? || icon.blank?

    trimmed_content = original_content.lstrip
    trimmed_content = sanitize(trimmed_content) if original_content.html_safe?
    trimmed_content
  end

  # Design-system icon buttons place the icon before or after a wrapped
  # <span> label in markup order; the DS keys the icon-edge padding off
  # `> .usa-icon:first-child:not(:last-child)` (and the mirror), so the label
  # must be an element. Icon-only buttons render just the icon.
  def parts
    return [content] unless icon
    return [icon_content] if icon_only?

    label = tag.span(content)
    icon_position == :right ? [label, icon_content] : [icon_content, label]
  end

  private

  def icon_only?
    icon.present? && content.blank?
  end

  def action
    if url
      if method && method != :get
        ->(**options, &block) { button_to(url, method:, **options, &block) }
      else
        ->(**options, &block) { link_to(url, **options, &block) }
      end
    else
      ->(**options, &block) { button_tag(**options, &block) }
    end
  end
end
