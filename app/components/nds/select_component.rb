# frozen_string_literal: true

module NDS
  # NDS floating-label select (NDS bucket only). Emits the design system's documented select
  # markup: a `usa-form-group` holding the `usa-label` and a `usa-combo-box[data-select-only]`
  # wrapper around the native `usa-select`. The `nds-select` pack adds `usa-input-group--floating`
  # and turns on the design system's select-only combo box, which floats the label inside a
  # read-only field. Without JavaScript the group stays a plain form group, so the native select
  # renders with its label above it (the design system's own no-JS floating-select rule nests
  # `:has()`, which browsers drop).
  class SelectComponent < BaseComponent
    attr_reader :form, :attribute, :label, :choices, :prompt, :selected, :hint, :hint_id,
                :error_message, :error_id, :select_options

    def initialize(
      form:,
      attribute:,
      label:,
      choices:,
      prompt: nil,
      selected: nil,
      hint: nil,
      hint_id: nil,
      error_message: nil,
      error_id: nil,
      **select_options
    )
      @form = form
      @attribute = attribute
      @label = label
      @choices = choices
      @prompt = prompt
      @selected = selected
      @hint = hint
      @hint_id = hint_id
      @error_message = error_message
      @error_id = error_id
      @select_options = select_options
    end

    def before_render
      super
      helpers.javascript_packs_tag_once('nds-select', preload_links_header: false)
    end

    def call
      # The floating label is positioned against the form group, so the hint and error sit after
      # it (as the select-only behavior places its own validation message), not inside it.
      content_tag(:div) do
        safe_join(
          [
            content_tag(:div, class: group_classes, data: { nds_floating_select: '' }) do
              safe_join(
                [
                  form.label(attribute, label, class: 'usa-label', for: select_id),
                  content_tag(
                    :div,
                    render_select,
                    class: 'usa-combo-box',
                    data: { select_only: '', placeholder: ' ' },
                  ),
                ],
              )
            end,
            (content_tag(:p, hint, id: resolved_hint_id, class: 'usa-hint') if hint.present?),
            if error_message.present?
              content_tag(:p, error_message, id: resolved_error_id, class: 'usa-error-message')
            end,
          ].compact,
        )
      end
    end

    def select_id
      select_options[:id].presence || form.field_id(attribute)
    end

    private

    def group_classes
      ['usa-form-group', 'margin-0',
       ('usa-form-group--error' if error_message.present?)].compact.join(' ')
    end

    def resolved_hint_id
      hint_id.presence || "#{select_id}_hint"
    end

    def resolved_error_id
      error_id.presence || "#{select_id}_error"
    end

    def render_select
      describedby = [
        (resolved_hint_id if hint.present?),
        (resolved_error_id if error_message.present?),
      ].compact
      aria = (select_options[:aria] || {}).merge(
        describedby: describedby.join(' ').presence,
        invalid: (true if error_message.present?),
      ).compact
      form.select(
        attribute,
        choices,
        { include_blank: prompt, selected: },
        select_options.except(:aria, :class, :id).merge(
          id: select_id,
          class: ['usa-select', *select_options[:class]].join(' '),
          aria: aria.presence,
        ).compact,
      )
    end
  end
end
