require 'rails_helper'

RSpec.describe NDS::AuthMethodCardComponent, type: :component do
  let(:options) do
    {
      icon: :chat,
      title: 'Text or phone call',
      description: 'We send a one-time code.',
      name: 'selection',
      value: 'phone',
    }
  end

  it 'renders the design-system authentication method card as a submit button' do
    rendered = render_inline(described_class.new(**options))

    expect(rendered).to have_css(
      'button.card.card--mfa.card--interactive[type="submit"][name="selection"][value="phone"]',
    )
    expect(rendered).to have_css('button .card__stack > .card__row > .usa-icon')
    expect(rendered).to have_css('button span.card__title', text: 'Text or phone call')
    expect(rendered).to have_css('button span.card__description', text: 'We send a one-time code.')
    expect(rendered).to have_css('button .card__trailing .usa-icon')
    expect(rendered).not_to have_css('button div, button p')
  end

  it 'renders badges before the title stack' do
    rendered = render_inline(
      described_class.new(**options, badges: [{ label: 'Added', variant: :success }]),
    )

    expect(rendered).to have_css('.card__body > span.badge.badge--success', text: 'Added')
    expect(rendered).to have_css('.card__body > .badge + .card__stack')
  end

  it 'disables the card and drops the chevron when disabled' do
    rendered = render_inline(described_class.new(**options, disabled: true))

    expect(rendered).to have_css('button.card--mfa[disabled][aria-disabled="true"]')
    expect(rendered).not_to have_css('.card__trailing')
  end
end
