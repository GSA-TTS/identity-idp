require 'rails_helper'

RSpec.describe NDS::LinkComponent, type: :component do
  it 'renders an anchor with the .link class to the url' do
    rendered = render_inline(NDS::LinkComponent.new(url: '/somewhere')) { 'Go' }
    expect(rendered).to have_css('a.link[href="/somewhere"]', text: 'Go')
  end

  it 'merges custom classes with .link' do
    rendered = render_inline(NDS::LinkComponent.new(url: '/x', class: 'link--nowrap')) { 'Go' }
    expect(rendered).to have_css('a.link.link--nowrap')
  end

  it 'passes through extra html options' do
    rendered = render_inline(
      NDS::LinkComponent.new(url: '/x', target: '_blank'),
    ) { 'Go' }
    expect(rendered).to have_css('a.link[target="_blank"]')
  end

  it 'opens in a new tab and tells screen readers when new_tab is set' do
    rendered = render_inline(NDS::LinkComponent.new(url: '/x', new_tab: true)) { 'Learn more' }
    expect(rendered).to have_css('a.link[href="/x"][target="_blank"]', text: 'Learn more')
    expect(rendered).to have_css('a.link .usa-sr-only', text: t('links.new_tab'))
  end
end
