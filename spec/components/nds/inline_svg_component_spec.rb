require 'rails_helper'

RSpec.describe NDS::InlineSvgComponent, type: :component do
  it 'inlines the asset as a decorative svg with the given attributes' do
    rendered = render_inline(
      described_class.new(asset: 'logo.svg', class: 'logo', width: 177, height: 24),
    )
    svg = rendered.at_css('svg.logo[width="177"][height="24"][aria-hidden="true"]')

    expect(svg['focusable']).to eq('false')

    expect(svg).to be_present
    expect(svg['viewBox']).to eq('0 0 292.1 39.47')
    expect(svg.at_css('path')).to be_present
  end

  it 'raises for an unknown asset' do
    expect { render_inline(described_class.new(asset: 'missing.svg')) }
      .to raise_error(ArgumentError)
  end
end
