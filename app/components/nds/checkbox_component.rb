# frozen_string_literal: true

module NDS
  # The design system's flat checkbox (checkbox-flat docs): a `.checkbox-group`
  # holding one `.checkbox` with its input, label text and optional description.
  # Pass `form:` and `attribute:` for a form-builder field, or `name:` (and
  # `value:`) for a standalone field. `variant:` picks the tile or bordered
  # input, and `regular_label:` the regular-weight label. Other options go to
  # the input.
  class CheckboxComponent < BaseComponent
    VARIANTS = {
      default: nil,
      tile: 'checkbox__input--tile',
      bordered: 'checkbox__input--bordered',
    }.freeze

    attr_reader :label, :form, :attribute, :name, :value, :checked, :description,
                :variant, :regular_label, :input_options

    def initialize(
      label:,
      form: nil,
      attribute: nil,
      name: nil,
      value: '1',
      checked: nil,
      description: nil,
      description_id: nil,
      variant: :default,
      regular_label: false,
      **input_options
    )
      @label = label
      @form = form
      @attribute = attribute
      @name = name
      @value = value
      @checked = checked
      @description = description
      @description_id = description_id
      @variant = variant.to_sym
      @regular_label = regular_label
      @input_options = input_options
    end

    def call
      tag.div(class: 'checkbox-group') do
        tag.div(class: 'checkbox') { safe_join([input, label_element]) }
      end
    end

    private

    def description_id
      @description_id || "#{(name || attribute).to_s.parameterize}-description"
    end

    def input
      options = input_options.merge(
        class: ['checkbox__input', VARIANTS.fetch(variant)].compact.join(' '),
      )
      if description.present?
        options[:aria] = { **input_options.fetch(:aria, {}), describedby: description_id }
      end

      if form
        form.check_box(attribute, options.merge({ checked: }.compact), value, '0')
      else
        check_box_tag(name, value, checked, options)
      end
    end

    def label_element
      label_class = ['checkbox__label', ('checkbox__label--regular' if regular_label)].compact
      contents = safe_join(
        [
          tag.span(label, class: 'checkbox__label-text'),
          description.presence &&
            tag.span(description, class: 'checkbox__label-description', id: description_id),
        ].compact,
      )

      if form
        form.label(attribute, class: label_class) { contents }
      else
        label_tag(name, contents, class: label_class)
      end
    end
  end
end
