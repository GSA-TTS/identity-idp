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
        link_error_message
        nil
      end

      private

      # Give the error message that the wrapper renders under the field an id, and add it to the
      # field's aria-describedby, so that screen readers read the error with the field. Fields
      # that name their own error element (ValidatedFieldComponent) already do this.
      def link_error_message
        return if !has_errors? || options[:error] == false || options.dig(:error_html, :id)

        error_id = "#{error_id_prefix}_error"
        options[:error_html] = (options[:error_html] || {}).merge(id: error_id)
        aria = input_html_options[:aria].is_a?(Hash) ? input_html_options[:aria] : {}
        input_html_options[:aria] = aria.merge(
          describedby: [*aria[:describedby], error_id].join(' '),
        )
      end

      def error_id_prefix
        input_html_options[:id].presence ||
          "#{@builder.object_name}_#{attribute_name}".gsub(/\]\[|[^-a-zA-Z0-9:.]/, '_').squeeze('_')
      end
    end
  end
end

SimpleForm.include_component(SimpleForm::Components::HTML5NoAriaRequired)
