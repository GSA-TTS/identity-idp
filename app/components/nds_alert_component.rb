# frozen_string_literal: true

# NDS bucket alert. Honors title:/dismissible:/action: and emits the NDS alert
# structure (dismiss mount wrapper, heading, action/close buttons) on standard
# USWDS selectors so the design system styles them. A standalone component
# (no legacy AlertComponent inheritance). Rendered by AlertComponent (the
# caller-facing entry point) when the render resolves to the NDS bucket, and
# directly by NDS-only components. Deleting this file + the render_as_nds
# delegation in AlertComponent removes the experiment.
class NDSAlertComponent < BaseComponent
  # Type -> USWDS modifier map for the NDS bucket. neutral (the NDS default)
  # maps to --info.
  NDS_MODIFIERS = {
    neutral: 'usa-alert--info',
    info: 'usa-alert--info',
    success: 'usa-alert--success',
    warning: 'usa-alert--warning',
    error: 'usa-alert--error',
    emergency: 'usa-alert--emergency',
  }.freeze

  attr_reader :type, :title, :message, :dismissible, :action, :callout, :text_tag, :tag_options

  validates_inclusion_of :type, in: [nil, *NDS_MODIFIERS.keys]
  validate :validate_action, unless: -> { action.blank? }

  def initialize(
    type: nil,
    title: nil,
    message: nil,
    dismissible: false,
    action: nil,
    callout: nil,
    text_tag: 'p',
    **tag_options
  )
    @type = type
    @title = title
    @message = message
    @dismissible = dismissible
    @action = action&.to_h&.symbolize_keys
    @callout = callout
    @text_tag = text_tag
    @tag_options = tag_options
  end

  def role
    type == :error ? 'alert' : 'status'
  end

  def content
    @message || super
  end

  def css_class
    classes = ['usa-alert', NDS_MODIFIERS.fetch(type || :neutral)]
    classes << 'usa-alert--with-action' if action?
    classes << 'usa-alert--with-callout' if callout.present?
    classes.concat(Array(tag_options[:class]))
    classes
  end

  def action?
    action.present?
  end

  def action_label
    action[:label]
  end

  def action_url
    action[:url]
  end

  def action_method
    action[:method]
  end

  # Secondary matches the DS docs' alert action button (alerts.md);
  # action: { variant: } overrides it.
  def action_variant
    action[:variant]&.to_sym || :secondary
  end

  private

  def validate_action
    return if action[:label].present? && action[:url].present?

    errors.add(:action, :incomplete, message: 'must include both label and url')
  end
end
