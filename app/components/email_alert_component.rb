# frozen_string_literal: true

# The email variant uses the alert's status classes without web-only controls or SVG masks.
class EmailAlertComponent < AlertComponent
  validates_inclusion_of :type, in: [:info, :warning]

  def initialize(type:, title: nil, message: nil)
    super(type:, title:, message:)
  end
end
