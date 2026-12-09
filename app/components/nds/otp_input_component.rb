# frozen_string_literal: true

module NDS
  # The design system's one-time code input (input-otp docs): a single text
  # field under a row of display slots, enhanced by the `lg-nds-input-otp`
  # behavior. Other options go to the field.
  class OtpInputComponent < BaseComponent
    attr_reader :form, :attribute, :length, :value, :pattern, :hint, :id, :input_options

    def initialize(
      form:,
      length:,
      pattern:,
      hint:,
      attribute: :code,
      value: nil,
      id: 'code',
      **input_options
    )
      @form = form
      @attribute = attribute
      @length = length
      @value = value.to_s
      @pattern = pattern
      @hint = hint
      @id = id
      @input_options = input_options
    end

    def call
      content_tag(:'lg-nds-input-otp') do
        tag.div(class: 'input-otp') do
          safe_join(
            [
              form.label(
                attribute, t('components.one_time_code_input.label'),
                class: 'input-otp__label', for: id
              ),
              tag.div(class: 'input-otp__shell') { safe_join([input, slots]) },
              tag.p(hint, class: 'input-otp__hint usa-sr-only', id: hint_id),
            ],
          )
        end
      end
    end

    private

    def hint_id
      "#{id}-hint"
    end

    def input
      form.text_field(
        attribute,
        value:,
        id:,
        class: 'input-otp__input usa-input__control',
        type: :text,
        pattern:,
        maxlength: length,
        autocomplete: 'one-time-code',
        autofocus: true,
        required: true,
        'aria-describedby': hint_id,
        **input_options,
      )
    end

    # Mirrors the enhancement script's state for the autofocused field with the
    # caret at the end, so the active slot doesn't move once the script runs.
    def slot_state(index)
      return [] unless index == [value.length, length - 1].min

      ['input-otp__slot--active', ('input-otp__slot--caret' if value.length < length)]
    end

    def slots
      tag.div(class: 'input-otp__slots', aria: { hidden: true }) do
        tag.div(class: 'input-otp__group') do
          safe_join(
            Array.new(length) do |i|
              tag.div(value[i], class: ['input-otp__slot', *slot_state(i)])
            end,
          )
        end
      end
    end
  end
end
