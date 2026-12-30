# frozen_string_literal: true

# Monkey-patch SimpleForm::ActionViewExtensions::FormHelper to apply a default `autocomplete`
# attribute, and to drop the default `margin-top-4` form class in the NDS layout, whose page
# components own the spacing.
#
# See: https://github.com/heartcombo/simple_form/blob/main/lib/simple_form/action_view_extensions/form_helper.rb

module Extensions
  SimpleForm::ActionViewExtensions::FormHelper.class_eval do
    prepend(
      Module.new do
        def simple_form_for(record, options = {}, &block)
          options[:html] ||= {}
          options[:html][:autocomplete] ||= 'off'
          if !options[:html].key?(:class) && respond_to?(:nds_layout?) && nds_layout?
            options[:html][:class] = simple_form_css_class(record, options)
          end
          super(record, options, &block)
        end
      end,
    )
  end
end
