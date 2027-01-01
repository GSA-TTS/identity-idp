require 'rails_helper'

RSpec.describe 'layouts/nds/base.html.erb' do
  before do
    view.title = 'Example'
  end

  it 'renders no refresh by default' do
    render

    expect(rendered).not_to include('http-equiv="refresh"')
  end

  it 'renders a noscript-only refresh for wait pages' do
    view.content_for(:noscript_meta_refresh) { '15' }

    render

    expect(rendered).to include('<noscript><meta content="15" http-equiv="refresh" /></noscript>')
    expect(rendered.scan('http-equiv="refresh"').length).to eq(1)
  end
end
