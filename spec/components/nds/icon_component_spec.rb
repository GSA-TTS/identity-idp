require 'rails_helper'

RSpec.describe NDS::IconComponent, type: :component do
  it 'inlines the design-system sprite symbol when the asset is in the sprite' do
    rendered = render_inline(NDS::IconComponent.new(icon: :lock, size: 24))
    svg = rendered.at_css('svg.usa-icon[width="24"][height="24"][aria-hidden="true"]')
    view_box, _fill, markup = described_class::SPRITE.fetch('lock')

    expect(svg).to be_present
    expect(svg.at_css('use')).to be_nil
    expect(svg['viewBox']).to eq(view_box)
    expect(svg.inner_html).to include(markup[/d="([^"]+)"/, 1])
  end

  it 'gives sprite symbols with internal ids unique ids per instance' do
    first = render_inline(NDS::IconComponent.new(icon: :info, size: 16)).at_css('svg')
    second = render_inline(NDS::IconComponent.new(icon: :info, size: 16)).at_css('svg')
    first_id = first.at_css('[id]')&.[]('id')

    expect(first_id).to be_present
    expect(first_id).not_to eq(second.at_css('[id]')['id'])
    expect(first.to_html).to include("url(##{first_id})")
  end

  it 'inlines the design-system library SVG in currentColor when not in the sprite' do
    rendered = render_inline(NDS::IconComponent.new(icon: :menu, size: 20))
    svg = rendered.at_css('svg.usa-icon')
    source = described_class::ICON_ROOT.join('library/menu.svg').read

    expect(svg).to be_present
    expect(svg.at_css('use')).to be_nil
    expect(svg['viewBox']).to eq(source[/\bviewBox="([^"]+)"/, 1])
    expect(svg.to_html).to include('fill="currentColor"')
    expect(svg.to_html).not_to include('#000c1f')
  end

  it 'keeps the source viewBox when a smaller size shares the 24px master drawing' do
    rendered = render_inline(NDS::IconComponent.new(icon: :chat, size: 16))

    expect(rendered.at_css('svg.usa-icon')['viewBox']).to eq('0 0 24 24')
  end

  it 'sets role/aria-label when a label is given' do
    rendered = render_inline(NDS::IconComponent.new(icon: :lock, size: 24, label: 'Secure'))

    expect(rendered).to have_css('svg.usa-icon[role="img"][aria-label="Secure"]')
    expect(rendered).not_to have_css('svg[aria-hidden]')
  end

  it 'merges caller classes and attributes' do
    rendered = render_inline(
      NDS::IconComponent.new(
        icon: :visibility, size: 16, class: 'masked-text__icon--revealed',
        hidden: true
      ),
    )

    expect(rendered).to have_css('svg.usa-icon.masked-text__icon--revealed[hidden]', visible: :all)
  end

  it 'maps idp icon names to design-system catalog keys' do
    {
      check: 'checkmark',
      content_copy: 'copy',
      expand_more: 'chevron-down',
      launch: 'external-link',
      visibility: 'visible-show',
      visibility_off: 'not-visible-hide',
      ellipsis: 'ellipse',
    }.each do |name, key|
      expect(described_class.new(icon: name).icon.to_s.tr('_', '-')).to eq(key)
    end
  end

  it 'validates the icon is in the design-system catalog' do
    expect { render_inline(NDS::IconComponent.new(icon: :not_a_real_icon)) }
      .to raise_error(ActiveModel::ValidationError)
  end

  it 'validates the size is available for the icon' do
    expect { render_inline(NDS::IconComponent.new(icon: :lock, size: 99)) }
      .to raise_error(ActiveModel::ValidationError)
  end

  it 'does not read idp-local icon artwork' do
    expect(Rails.root.join('app/assets/images/nds/icons')).not_to exist
  end
end
