require 'rails_helper'

RSpec.describe NDS::TruncateMiddleComponent, type: :component do
  it 'keeps the end of an email name and its domain together' do
    rendered = render_inline(described_class.new(text: 'averyveryverylongname@example.gov'))

    expect(rendered).to have_css(
      'span.truncate-middle[title="averyveryverylongname@example.gov"]',
      text: 'averyveryverylongname@example.gov',
    )
    expect(rendered).to have_css('.truncate-middle__start', exact_text: 'averyveryverylongn')
    expect(rendered).to have_css('.truncate-middle__end', exact_text: 'ame@example.gov')
  end

  it 'keeps short email names whole in the end part' do
    rendered = render_inline(described_class.new(text: 'jo@example.gov'))

    expect(rendered).not_to have_css('.truncate-middle__start')
    expect(rendered).to have_css('.truncate-middle__end', exact_text: 'jo@example.gov')
  end

  it 'splits other text in half' do
    rendered = render_inline(described_class.new(text: 'abcdefghijklmnop', class: 'extra'))

    expect(rendered).to have_css('span.truncate-middle.extra')
    expect(rendered).to have_css('.truncate-middle__start', exact_text: 'abcdefgh')
    expect(rendered).to have_css('.truncate-middle__end', exact_text: 'ijklmnop')
  end

  it 'keeps text with a short start whole in the end part' do
    rendered = render_inline(described_class.new(text: 'abcdef'))

    expect(rendered).not_to have_css('.truncate-middle__start')
    expect(rendered).to have_css('.truncate-middle__end', exact_text: 'abcdef')
  end
end
