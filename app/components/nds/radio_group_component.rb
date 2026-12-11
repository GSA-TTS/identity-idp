# frozen_string_literal: true

module NDS
  # The design system's flat radio group (radio-buttons docs): a fieldset whose
  # `.radio-group` card holds one `.radio` row per option. Pass `form:` and
  # `attribute:` for a form-builder field, or `name:` for a standalone field.
  # `legend_hidden:` keeps the legend for screen readers only. An option's `lang:`
  # marks its input and label as another language. `error_message:`
  # renders the error below the group and ties it to every input. Other options
  # go to every input.
  #
  #   render NDS::RadioGroupComponent.new(form: f, attribute: :choice, legend: 'Pick') do |group|
  #     group.with_option(value: :a, label: 'A', checked: true)
  #     group.with_option(value: :b, label: 'B', disabled: true)
  #   end
  class RadioGroupComponent < BaseComponent
    class OptionComponent < BaseComponent
      attr_reader :value, :label, :checked, :disabled, :lang

      def initialize(value:, label:, checked: false, disabled: false, lang: nil)
        @value = value
        @label = label
        @checked = checked
        @disabled = disabled
        @lang = lang
      end

      def call = ''
    end

    renders_many :options, OptionComponent

    attr_reader :legend, :form, :attribute, :name, :legend_hidden, :error_message, :input_options

    def initialize(legend:, form: nil, attribute: nil, name: nil, legend_hidden: false,
                   error_message: nil, **input_options)
      @legend = legend
      @form = form
      @attribute = attribute
      @name = name
      @legend_hidden = legend_hidden
      @error_message = error_message
      @input_options = input_options
    end

    def call
      tag.fieldset(class: 'usa-fieldset') do
        safe_join(
          [
            tag.legend(
              legend,
              class: legend_hidden ? 'usa-sr-only' : 'usa-legend usa-legend--label',
            ),
            tag.div(class: 'radio-group') do
              safe_join(
                options.map do |option|
                  tag.div(class: 'radio') do
                    option_contents(option)
                  end
                end,
              )
            end,
            (if error_message.present?
               tag.p(
                 error_message, id: error_id,
                                class: 'usa-error-message'
               )
             end),
          ].compact,
        )
      end
    end

    private

    def error_id
      "#{form ? form.field_id(attribute) : sanitize_to_id(name)}_error"
    end

    def option_contents(option)
      input_attrs = input_options.merge(
        class: 'radio__input',
        checked: option.checked,
        disabled: option.disabled,
        lang: option.lang,
      )
      if error_message.present?
        input_attrs[:aria] =
          input_options.fetch(:aria, {}).merge(invalid: true, describedby: error_id)
      end

      if form
        safe_join(
          [
            form.radio_button(attribute, option.value, input_attrs),
            form.label(
              attribute, option.label, value: option.value, class: 'radio__label', lang: option.lang
            ),
          ],
        )
      else
        id = "#{sanitize_to_id(name)}_#{sanitize_to_id(option.value)}"
        safe_join(
          [
            radio_button_tag(name, option.value, option.checked, input_attrs.merge(id:)),
            label_tag(id, option.label, class: 'radio__label', lang: option.lang),
          ],
        )
      end
    end
  end
end
