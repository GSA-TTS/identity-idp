# frozen_string_literal: true

module NDS
  # Shows text on one line, cutting it from the middle so the end stays visible.
  # Emails keep the last few characters of the name and the whole domain.
  class TruncateMiddleComponent < BaseComponent
    EMAIL_NAME_TAIL = 3
    MIN_START_LENGTH = 6

    attr_reader :text, :tag_options

    def initialize(text:, **tag_options)
      @text = text.to_s
      @tag_options = tag_options
    end

    def call
      start, finish = parts
      content_tag(
        :span,
        **tag_options,
        class: ['truncate-middle', *tag_options[:class]],
        title: text,
      ) do
        safe_join(
          [
            (content_tag(:span, start, class: 'truncate-middle__start') if start.present?),
            content_tag(:span, finish, class: 'truncate-middle__end'),
          ],
        )
      end
    end

    def parts
      split_at = text.rindex('@')
      split_at = split_at ? [split_at - EMAIL_NAME_TAIL, 0].max : (text.length / 2.0).ceil
      return ['', text] if split_at < MIN_START_LENGTH
      [text[0...split_at], text[split_at..]]
    end
  end
end
