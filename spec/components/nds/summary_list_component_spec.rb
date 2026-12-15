require 'rails_helper'

RSpec.describe NDS::SummaryListComponent, type: :component do
  it 'renders labeled rows in an elevated card' do
    render_inline(described_class.new) do |list|
      list.with_row(label: 'First name') { 'Jane' }
      list.with_row(label: 'Last name') { 'Doe' }
    end

    expect(page).to have_css('.card.card--elevated dl.nds-summary > .nds-summary__row', count: 2)
    expect(page).to have_css(
      '.nds-summary__row > .nds-summary__cell > dt.nds-summary__label',
      text: 'First name',
    )
    expect(page).to have_css('.nds-summary__cell > dd.nds-summary__value', text: 'Jane')
    expect(page).not_to have_css('.nds-summary__action')
  end

  it 'renders a flat bordered card when not elevated' do
    render_inline(described_class.new(elevated: false)) do |list|
      list.with_row(label: 'First name') { 'Jane' }
    end

    expect(page).to have_css('.card dl.nds-summary')
    expect(page).not_to have_css('.card--elevated')
  end

  it 'adds a medium tertiary Edit action with an accessible label' do
    render_inline(described_class.new(padding: :compact)) do |list|
      list.with_row(label: 'Address', edit_url: '/address', edit_label: 'Update address') do
        '1 Main St'
      end
    end

    expect(page).to have_css('.card.card--compact.card--elevated')
    expect(page).to have_css(
      '.nds-summary__row > div.nds-summary__action > ' \
      'a.usa-button[href="/address"][aria-label="Update address"]',
      text: t('forms.buttons.edit'),
    )
  end

  it 'logs clicks on the Edit action when given an event name' do
    render_inline(described_class.new) do |list|
      list.with_row(
        label: 'SSN', edit_url: '/ssn', edit_label: 'Update SSN', edit_event: 'ssn_click',
      ) do
        '•••'
      end
    end

    expect(page).to have_css(
      ".nds-summary__row > lg-click-observer.nds-summary__action[event-name='ssn_click'] " \
      "a[href='/ssn']",
    )
  end

  it 'renders a footer inside the card below the rows' do
    render_inline(described_class.new) do |list|
      list.with_row(label: 'First name') { 'Jane' }
      list.with_footer { '<button>Continue</button>'.html_safe }
    end

    expect(page).to have_css('.card--elevated .stack > dl.nds-summary + button', text: 'Continue')
  end
end
