# frozen_string_literal: true

module NDS
  # The design system's one-time code input (input-otp docs): a single text
  # field under a row of display slots, enhanced by the `lg-nds-input-otp`
  # behavior. Other options go to the field. Like NDS::InputComponent, it carries
  # its validation messages and a `[data-nds-error]` region, so submitting an
  # empty or incomplete code shows an inline error instead of a browser bubble.
  class OtpInputComponent < BaseComponent
    attr_reader :form, :attribute, :length, :value, :pattern, :hint, :id, :error_message,
                :input_options

    def initialize(
      form:,
      length:,
      pattern:,
      hint:,
      attribute: :code,
      value: nil,
      id: 'code',
      error_message: nil,
      **input_options
    )
      @form = form
      @attribute = attribute
      @length = length
      @value = value.to_s
      @pattern = pattern
      @hint = hint
      @id = id
      @error_message = error_message
      @input_options = input_options
    end

    def before_render
      super
      helpers.javascript_packs_tag_once('input_component', preload_links_header: false)
    end

    def call
      content_tag(:'lg-nds-input-otp') do
        messages = validation_messages.to_json
        tag.div(class: 'input-otp', data: { nds_validation_messages: messages }) do
          safe_join(
            [
              form.label(
                attribute, t('components.one_time_code_input.label'),
                class: 'input-otp__label', for: id
              ),
              tag.div(class: 'input-otp__shell') { safe_join([input, slots]) },
              error_region,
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

    def error_id
      "#{id}_nds_error"
    end

    def validation_messages
      message = t('errors.messages.otp_format')
      { valueMissing: message, patternMismatch: message, tooShort: message }
    end

    def error_region
      tag.p(
        class: ['usa-input__error', 'usa-error-message',
                ('usa-input__error--visible' if error_message.present?)],
        data: { nds_error: '' },
        id: error_id,
        aria: { live: 'polite' },
      ) do
        safe_join(
          [
            render(NDS::IconComponent.new(icon: :error)),
            tag.span(error_message, class: 'usa-input__error-inner'),
          ],
        )
      end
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
