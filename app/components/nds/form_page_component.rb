# frozen_string_literal: true

module NDS
  # Net-new NDS page scaffold; only renders in the NDS layout. Emits auth and
  # divider classes styled by the NDS bundle, and uses NDS::StackComponent for
  # the centered intro.
  class FormPageComponent < BaseComponent
    renders_one :alert
    renders_one :media
    renders_one :body
    renders_one :actions

    attr_reader :title, :subtitle, :alert_position, :divider, :intro_gap, :class_name,
                :html_options

    def initialize(
      title:,
      subtitle: nil,
      alert_position: :above,
      divider: false,
      intro_gap: nil,
      class_name: nil,
      **html_options
    )
      @title = title
      @subtitle = subtitle
      @alert_position = alert_position.to_sym
      @divider = divider
      @intro_gap = intro_gap
      @class_name = class_name
      @html_options = html_options
    end

    # The DS intro stack puts 12px between the title and subtitle. Product Flows uses 16px
    # (most pages) or 8px; intro_gap: 16 / 8 adds a 4px padding-top / -4px margin-top
    # utility on a wrapper around the subtitle.
    INTRO_GAP_CLASSES = { 8 => 'margin-top-neg-05', 16 => 'padding-top-05' }.freeze

    def intro_gap_class
      INTRO_GAP_CLASSES[intro_gap.to_i]
    end

    def alert_below?
      alert_position == :below
    end

    def css_class
      ['auth', 'auth--form-page', class_name, html_options[:class]].compact
    end

    def flash_component
      @flash_component ||= FlashComponent.new(flash: helpers.flash)
    end

    def claim_flash!
      return false if helpers.content_for?(:form_page_flash)

      helpers.content_for(:form_page_flash, 'true')
      helpers.content_for(:skip_layout_flash, 'true')
      true
    end
  end
end
