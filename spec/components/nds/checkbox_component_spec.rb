require 'rails_helper'

RSpec.describe NDS::CheckboxComponent, type: :component do
  it 'renders a standalone flat checkbox with its label and description' do
    render_inline(
      described_class.new(
        name: 'phone[make_default]',
        label: 'Make default',
        description: 'Used first',
        variant: :tile,
        checked: true,
      ),
    )

    expect(page).to have_css(
      '.checkbox-group > .checkbox > input.checkbox__input.checkbox__input--tile' \
        '#phone_make_default[name="phone[make_default]"][checked]' \
        '[aria-describedby="phone-make_default-description"]',
    )
    expect(page).to have_css(
      'label.checkbox__label[for="phone_make_default"] .checkbox__label-text',
      text: 'Make default',
    )
    expect(page).to have_css('#phone-make_default-description.checkbox__label-description')
  end

  it 'renders a regular-weight label without a description' do
    render_inline(described_class.new(name: 'accept', label: 'I agree', regular_label: true))

    expect(page).to have_css('label.checkbox__label.checkbox__label--regular[for="accept"]')
    expect(page).not_to have_css('.checkbox__label-description')
    expect(page).not_to have_css('input[aria-describedby]')
  end
end
