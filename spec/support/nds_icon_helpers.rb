module NdsIconHelpers
  # CSS selector for the inlined drawing of a design-system sprite icon.
  def nds_sprite_icon_path(icon)
    "path[d='#{NDS::IconComponent::SPRITE.fetch(icon)[2][/ d="([^"]+)"/, 1]}']"
  end
end

RSpec.configure do |config|
  config.include NdsIconHelpers
end
