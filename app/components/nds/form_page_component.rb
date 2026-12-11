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

    # status: renders the matching status icon above the centered intro, with the body as
    # muted copy.
    STATUS_ICONS = {
      error: :error,
      warning: :warning,
      success: :check_circle,
      info: :info,
    }.freeze

    attr_reader :title, :subtitle, :subtitle_emphasis, :status, :alert_position,
                :divider, :class_name, :html_options

    validates :status, inclusion: { in: STATUS_ICONS.keys }, allow_nil: true

    # @param [Boolean] subtitle_emphasis Keeps <strong> text in the subtitle bold.
    # @param [Symbol, nil] status :error, :warning, :success or :info renders the status icon in
    #   place of the media slot, and wraps the body in muted copy.
    def initialize(
      title:,
      subtitle: nil,
      subtitle_emphasis: false,
      status: nil,
      alert_position: :above,
      divider: false,
      class_name: nil,
      **html_options
    )
      @title = title
      @subtitle = subtitle
      @subtitle_emphasis = subtitle_emphasis
      @status = status&.to_sym
      @alert_position = alert_position.to_sym
      @divider = divider
      @class_name = class_name
      @html_options = html_options
    end

    def alert_below?
      alert_position == :below
    end

    def css_class
      ['auth', 'auth--form-page', class_name, html_options[:class]].compact
    end

    def status_page?
      status.present?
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
