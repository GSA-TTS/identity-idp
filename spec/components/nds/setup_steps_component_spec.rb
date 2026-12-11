require 'rails_helper'

RSpec.describe NDS::SetupStepsComponent, type: :component do
  it 'renders numbered NDS step cards with optional descriptions and content' do
    rendered = render_inline(described_class.new) do |steps|
      steps.with_step(heading: 'First') { 'Step content' }
      steps.with_step(heading: 'Second', description: 'Details')
    end

    expect(rendered).to have_css(
      'ol.setup-steps > li > div.card > .card__inner > .card__body',
      count: 2,
    )
    expect(rendered).to have_css(
      'li:nth-child(1) .card__stack > ol.usa-list.setup-steps__heading[start="1"] > ' \
      'li.text-body-emphasis',
      text: 'First',
    )
    expect(rendered).to have_css('li:nth-child(1) .card__body', text: 'Step content')
    expect(rendered).to have_css(
      'li:nth-child(2) ol.setup-steps__heading[start="2"]',
      text: 'Second',
    )
    expect(rendered).to have_css(
      'li:nth-child(2) .card__stack > p.card__description',
      text: 'Details',
    )
    expect(rendered).to have_css('li:nth-child(1) .card__description', count: 0)
  end
end
