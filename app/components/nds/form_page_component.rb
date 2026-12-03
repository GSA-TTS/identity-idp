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

    attr_reader :title, :subtitle, :intro_gap, :responsive_heading, :alert_position, :divider,
                :class_name, :html_options

    def initialize(
      title:,
      subtitle: nil,
      intro_gap: nil,
      responsive_heading: false,
      alert_position: :above,
      divider: false,
      class_name: nil,
      **html_options
    )
      @title = title
      @subtitle = subtitle
      @intro_gap = intro_gap
      @responsive_heading = responsive_heading
      @alert_position = alert_position.to_sym
      @divider = divider
      @class_name = class_name
      @html_options = html_options
    end

    # responsive_heading: renders the title with the DS `status-page__heading`
    # (36px desktop, 24px under 768px). `.auth__intro h1` would override it, so
    # the intro stack drops `auth__intro` and keeps the same centered stack.
    def intro_class
      'auth__intro' unless responsive_heading
    end

    def heading_class
      'status-page__heading margin-0' if responsive_heading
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
