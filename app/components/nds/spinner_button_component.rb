# frozen_string_literal: true

module NDS
  # NDS button with the design system's loading pattern (spinner docs, "In a
  # button"), for the NDS bucket only: an NDSButtonComponent holding a hidden
  # `.nds-spinner` and a `[data-spinner-label]` label, plus a separate
  # `.usa-sr-only[role=status]` region for the action message. It is driven by
  # the existing <lg-spinner-button> element (same `spin-on-click` /
  # `long-wait-duration-ms` / `toggleSpinner()` contract as
  # SpinnerButtonComponent), which shows the spinner and keeps the label as
  # visually hidden text while loading. The spinner is the only visible loading
  # state; the action message stays screen-reader only.
  class SpinnerButtonComponent < BaseComponent
    DEFAULT_LONG_WAIT_DURATION = ::SpinnerButtonComponent::DEFAULT_LONG_WAIT_DURATION

    attr_reader :action_message, :spin_on_click, :long_wait_duration,
                :wrapper_options, :button_options

    # Reuse the legacy component's built pack (the lg-spinner-button element);
    # webpack keys entries by basename, so a same-named NDS sidecar would collide.
    def self.scripts
      ::SpinnerButtonComponent.scripts
    end

    def initialize(
      action_message: nil,
      spin_on_click: nil,
      long_wait_duration: DEFAULT_LONG_WAIT_DURATION,
      wrapper_options: {},
      **button_options
    )
      @action_message = action_message
      @spin_on_click = spin_on_click
      @long_wait_duration = long_wait_duration
      @wrapper_options = wrapper_options
      @button_options = button_options
    end

    def call
      content_tag(
        :'lg-spinner-button',
        **wrapper_options,
        'spin-on-click': spin_on_click,
        'long-wait-duration-ms': long_wait_duration.in_milliseconds,
      ) do
        safe_join([button, status].compact)
      end
    end

    private

    def button
      # ButtonComponent resolves to NDSButtonComponent in the NDS bucket and drops the legacy
      # boolean options (full_width:, outline:, …) that would otherwise leak as HTML attributes.
      render ButtonComponent.new(type: :button, **button_options).with_content(
        safe_join(
          [
            tag.span('', class: 'nds-spinner', aria: { hidden: true }, hidden: true),
            tag.span(content, data: { spinner_label: '' }),
          ],
        ),
      )
    end

    def status
      return if action_message.blank?

      tag.div('', class: 'usa-sr-only', role: 'status', data: { message: action_message })
    end
  end
end
