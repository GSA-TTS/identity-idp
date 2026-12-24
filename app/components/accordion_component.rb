# frozen_string_literal: true

class AccordionComponent < BaseComponent
  renders_one :header

  attr_reader :bordered, :elevated, :tag_options

  def initialize(bordered: true, elevated: false, **tag_options)
    @bordered = bordered
    @elevated = elevated
    @tag_options = tag_options
  end

  def css_class
    classes = ['usa-accordion', *tag_options[:class]]
    classes << 'usa-accordion--bordered' if bordered
    classes << 'usa-accordion--elevated' if elevated
    classes
  end

  # The refreshed layout renders the panel collapsed, matching aria-expanded, so
  # it doesn't paint open and then close when the accordion script runs.
  def collapsed?
    helpers.respond_to?(:nds_layout?) && helpers.nds_layout?
  end
end
