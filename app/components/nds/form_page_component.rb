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

    # Product Flows form pages put 16px between the heading and the description
    # (the DS intro stack uses 12px) on every screen checked across flows.
    DEFAULT_INTRO_GAP = 16

    attr_reader :title, :subtitle, :intro_gap, :responsive_heading, :alert_position, :divider,
                :class_name, :html_options

    # @param [Integer, nil] intro_gap Heading-to-description gap (a DS stack--gap-N); nil keeps
    #   the DS intro default (12px).
    # @param [Boolean] responsive_heading Product Flows headings are 36px on desktop and 24px on
    #   mobile, which the DS status-page__heading gives; false keeps the DS .auth__intro h1 (36px
    #   at every width).
    def initialize(
      title:,
      subtitle: nil,
      intro_gap: DEFAULT_INTRO_GAP,
      responsive_heading: true,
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

    # `.auth__intro h1` outranks `.status-page__heading`, so the responsive heading keeps the same
    # centered stack without `auth__intro`.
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
