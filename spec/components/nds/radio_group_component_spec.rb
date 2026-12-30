require 'rails_helper'

RSpec.describe NDS::RadioGroupComponent, type: :component do
  it 'renders a flat radio group with a visible legend' do
    render_inline(
      described_class.new(
        name: 'contact',
        legend: 'How should we contact you?',
      ),
    ) do |group|
      group.with_option(value: :email, label: 'Email', checked: true)
      group.with_option(value: :phone, label: 'Phone', disabled: true)
    end

    expect(page).to have_css(
      'fieldset.usa-fieldset > legend.usa-legend',
      text: 'How should we contact you?',
    )
    expect(page).to have_css(
      '.radio-group > .radio > input.radio__input#contact_email[type=radio][value=email][checked]',
    )
    expect(page).to have_css('label.radio__label[for="contact_email"]', text: 'Email')
    expect(page).to have_css('input.radio__input#contact_phone[disabled]:not([checked])')
  end

  it 'hides the legend visually and passes input options to every option' do
    render_inline(
      described_class.new(name: 'id_type', legend: 'Pick one', legend_hidden: true, required: true),
    ) do |group|
      group.with_option(value: :a, label: 'A')
      group.with_option(value: :b, label: 'B')
    end

    expect(page).to have_css('legend.usa-sr-only', text: 'Pick one')
    expect(page).to have_css('input.radio__input[required]', count: 2)
  end

  it 'marks an option input and label with its language' do
    render_inline(described_class.new(name: 'locale', legend: 'Language')) do |group|
      group.with_option(value: :es, label: 'Español', lang: :es)
      group.with_option(value: :en, label: 'English')
    end

    expect(page).to have_css("input.radio__input[value='es'][lang='es']")
    expect(page).to have_css(".radio__label[lang='es']", text: 'Español')
    expect(page).not_to have_css("input.radio__input[value='en'][lang]")
  end

  it 'ties an error message to every option' do
    render_inline(
      described_class.new(name: 'id_type', legend: 'Pick one', error_message: 'Choose one'),
    ) do |group|
      group.with_option(value: :a, label: 'A')
      group.with_option(value: :b, label: 'B')
    end

    expect(page).to have_css('.radio-group + p.usa-error-message#id_type_error', text: 'Choose one')
    expect(page).to have_css(
      'input.radio__input[aria-invalid="true"][aria-describedby="id_type_error"]',
      count: 2,
    )
  end
end
