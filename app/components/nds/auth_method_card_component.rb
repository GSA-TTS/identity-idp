# frozen_string_literal: true

module NDS
  # The design system's authentication method card: a whole-card submit button
  # with optional badges, a leading method icon, a title, a description and a
  # chevron. Renders the `card card--mfa card--interactive` markup from the
  # design system's cards docs, with spans because it is a <button>.
  class AuthMethodCardComponent < BaseComponent
    attr_reader :icon, :title, :description, :badges, :disabled, :tag_options

    alias_method :disabled?, :disabled

    # badges: [{ label:, variant: :primary | :success }]
    def initialize(icon:, title:, description: nil, badges: [], disabled: false, **tag_options)
      @icon = icon
      @title = title
      @description = description
      @badges = badges
      @disabled = disabled
      @tag_options = tag_options
    end

    def card_options
      {
        button: true,
        type: :submit,
        disabled: disabled?,
        'aria-disabled': disabled?,
        **tag_options,
        class: ['card--mfa', *tag_options[:class]],
      }
    end
  end
end
