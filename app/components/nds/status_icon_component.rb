# frozen_string_literal: true

module NDS
  # Renders the design system's status icon (`.nds-status-icon`): a 56px
  # status-tinted circle around a 24px glyph. The glyph defaults to the
  # status's icon; pass `icon:` for another glyph.
  class StatusIconComponent < BaseComponent
    ICONS = {
      error: :error,
      warning: :warning,
      success: :check_circle,
      info: :info,
    }.freeze

    attr_reader :status, :icon, :icon_size, :label, :tag_options

    validates :status, inclusion: { in: ICONS.keys }

    def initialize(status:, icon: nil, icon_size: 24, label: nil, **tag_options)
      @status = status.to_sym
      @icon = icon || ICONS[@status]
      @icon_size = icon_size
      @label = label
      @tag_options = tag_options
    end

    def call
      tag.span(
        **tag_options,
        class: ['nds-status-icon', "nds-status-icon--#{status}", *tag_options[:class]],
      ) do
        render NDS::IconComponent.new(icon:, size: icon_size, label:)
      end
    end
  end
end
