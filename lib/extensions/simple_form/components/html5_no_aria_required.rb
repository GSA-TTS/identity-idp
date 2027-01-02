# frozen_string_literal: true

module SimpleForm
  module Components
    module HTML5NoAriaRequired
      include HTML5

      def html5_no_aria_required(_wrapper_options)
        @html5 = true

        input_html_options[:required] = input_html_required_option
        # Render aria-invalid once. A field that sets `aria: { invalid: }` itself keeps that value,
        # unless the field has an error: then it must be announced as invalid, also when the view
        # set `invalid: false` for the state before submitting.
        aria = input_html_options[:aria]
        if aria.is_a?(Hash) && aria.key?(:invalid)
          input_html_options[:aria] = aria.merge(invalid: true) if has_errors?
        else
          input_html_options[:'aria-invalid'] = has_errors? || nil
        end
        nil
      end
    end
  end
end

SimpleForm.include_component(SimpleForm::Components::HTML5NoAriaRequired)
