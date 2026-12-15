# frozen_string_literal: true

# NDS badge. Renders a <span class="badge badge--<variant>"> with an optional
# icon and content. A standalone component (no legacy BadgeComponent
# inheritance, so its legacy sidecar stylesheet and ::IconComponent never load
# in the NDS bucket). Instantiated by BadgeComponent when a render resolves to
# the NDS bucket; call sites always use BadgeComponent directly.
class NDSBadgeComponent < BaseComponent
  VARIANTS = {
    primary: 'badge--primary',
    secondary: 'badge--secondary',
    tertiary: 'badge--tertiary',
    success: 'badge--success',
    error: 'badge--error',
    warning: 'badge--warning',
    info: 'badge--info',
  }.freeze

  attr_reader :icon, :variant, :tag_options

  def initialize(icon: nil, variant: :primary, **tag_options)
    @icon = icon&.to_sym
    @variant = variant.to_sym
    @tag_options = tag_options
  end

  def css_class
    classes = ['badge', VARIANTS.fetch(variant), *tag_options[:class]]
    classes << 'badge--icon-only' if icon_only?
    classes
  end

  def parts
    return [icon_content] if icon_only?

    [content]
  end

  def icon_content
    render NDS::IconComponent.new(icon:, size: 16) if icon
  end

  private

  def icon_only?
    icon.present? && content.blank?
  end
end
