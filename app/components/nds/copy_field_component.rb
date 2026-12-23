# frozen_string_literal: true

module NDS
  # A read-only floating-label field (floating-label-input docs) whose trailing
  # icon button copies `value` through `lg-clipboard-button` and confirms with a
  # text-only toast. `display_value` is what the field shows, e.g. grouped.
  class CopyFieldComponent < BaseComponent
    attr_reader :id, :label, :value, :display_value, :description, :toast_message, :rows

    def initialize(
      id:,
      label:,
      value:,
      toast_message:,
      display_value: value,
      description: nil,
      rows: 2
    )
      @id = id
      @label = label
      @value = value
      @display_value = display_value
      @description = description
      @toast_message = toast_message
      @rows = rows
    end

    def description_id
      "#{id}-description" if description.present?
    end
  end
end
