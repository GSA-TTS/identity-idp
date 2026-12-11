# frozen_string_literal: true

class FlashComponent < BaseComponent
  VALID_FLASH_TYPES = %w[error info success warning other notice alert session_timed_out].freeze

  attr_reader :flash

  def initialize(flash:)
    @flash = flash
  end

  def alerts
    flash
      .to_hash
      .slice(*VALID_FLASH_TYPES)
      .select { |_flash_type, message| message.present? }
      .map { |flash_type, message| [alert_type(flash_type), message] }
  end

  # Refreshed layouts space alerts with the page's stack gap.
  def alert_class
    'margin-bottom-4' unless nds_layout?
  end

  def nds_layout?
    helpers.respond_to?(:nds_layout?) && helpers.nds_layout?
  end

  def title_for(type)
    flash.to_hash['success_title'].presence if type == :success
  end

  def alert_type(flash_type)
    case flash_type
    when 'notice'
      :info
    when 'session_timed_out'
      :info
    when 'alert'
      :error
    else
      flash_type.to_sym
    end
  end
end
