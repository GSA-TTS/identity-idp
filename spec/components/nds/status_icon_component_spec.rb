require 'rails_helper'

RSpec.describe NDS::StatusIconComponent, type: :component do
  it 'renders the status icon with the status glyph' do
    rendered = render_inline(described_class.new(status: :warning, class: 'status-page__media'))

    expect(rendered).to have_css(
      'span.nds-status-icon.nds-status-icon--warning.status-page__media > svg.usa-icon',
      visible: :all,
    )
  end

  it 'renders another glyph when given' do
    rendered = render_inline(described_class.new(status: :info, icon: :lock))

    expect(rendered).to have_css("svg.usa-icon #{nds_sprite_icon_path('lock')}")
  end
end
