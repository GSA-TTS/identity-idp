# frozen_string_literal: true

module NDS
  # Renders the design system's code list (`.code-list`): single-use codes in
  # the mono face, flowing down two balanced columns.
  class CodeListComponent < BaseComponent
    attr_reader :codes, :tag_options

    def initialize(codes:, **tag_options)
      @codes = codes
      @tag_options = tag_options
    end

    def call
      content_tag(:ul, **tag_options, class: ['code-list', *tag_options[:class]]) do
        safe_join(codes.map { |code| tag.li(code, class: 'code-list__item') })
      end
    end
  end
end
