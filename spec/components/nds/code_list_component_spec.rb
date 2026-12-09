require 'rails_helper'

RSpec.describe NDS::CodeListComponent, type: :component do
  it 'renders each code as a code list item' do
    rendered = render_inline(described_class.new(codes: %w[AAAA-BBBB BBBB-CCCC]))

    expect(rendered).to have_css('ul.code-list > li.code-list__item', count: 2)
    expect(rendered).to have_css('li.code-list__item:first-child', text: 'AAAA-BBBB')
  end
end
