# frozen_string_literal: true

# NDS A/B bucket button. Honors gsa-staging's variant:/size:/icon_position: API,
# emitted on standard USWDS `.usa-button` selectors so Path 4's nds overlay
# styles them. Rendered by ButtonComponent (the caller-facing entry point) when
# the render resolves to the NDS bucket; not instantiated by call sites
# directly. Deleting this file + the delegation branch in ButtonComponent tears
# the experiment down cleanly.
class NDSButtonComponent < ButtonComponent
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

  # Design-system icon; ButtonComponent#icon_content renders the legacy
  # ::IconComponent. Sized by the design system's `.usa-button > .usa-icon`.
  def icon_content
    render NDS::IconComponent.new(icon:, size: 20) if icon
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
end
