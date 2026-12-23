require 'rails_helper'

RSpec.describe NDS::OtpInputComponent, type: :component do
  let(:form) { SimpleForm::FormBuilder.new('', {}, vc_test_controller.view_context, {}) }
  let(:options) do
    {
      form:,
      length: 6,
      pattern: '[0-9]*',
      hint: 'Enter the 6-digit code',
    }
  end

  subject(:rendered) { render_inline NDS::OtpInputComponent.new(**options) }

  it 'renders inside the lg-nds-input-otp element' do
    expect(rendered).to have_css('lg-nds-input-otp > .input-otp')
  end

  it 'renders a labelled one-time code field' do
    expect(rendered).to have_css(
      'label.input-otp__label[for="code"]',
      text: t('components.one_time_code_input.label'),
    )

    field = rendered.at_css('.input-otp__shell input#code')
    expect(field['class']).to include('input-otp__input', 'usa-input__control')
    expect(field['type']).to eq('text')
    expect(field['name']).to eq('code')
    expect(field['pattern']).to eq('[0-9]*')
    expect(field['maxlength']).to eq('6')
    expect(field['autocomplete']).to eq('one-time-code')
    expect(field['autofocus']).to eq('autofocus')
    expect(field['required']).to eq('required')
  end

  it 'describes the field with a screen-reader-only hint' do
    expect(rendered.at_css('input#code')['aria-describedby']).to eq('code-hint')
    expect(rendered).to have_css(
      'p#code-hint.input-otp__hint.usa-sr-only',
      text: 'Enter the 6-digit code',
      visible: :all,
    )
  end

  it 'renders one hidden display slot per character' do
    expect(rendered).to have_css('.input-otp__slots[aria-hidden="true"]', visible: :all)
    expect(rendered.css('.input-otp__group > .input-otp__slot').size).to eq(6)
  end

  it 'marks the first slot active with a caret when empty' do
    slots = rendered.css('.input-otp__slot')

    expect(slots.first['class']).to include('input-otp__slot--active', 'input-otp__slot--caret')
    expect(slots.drop(1).map { |slot| slot['class'] }).to all(eq('input-otp__slot'))
  end

  context 'with a partial value' do
    let(:options) { super().merge(value: '123') }

    it 'fills the slots and marks the next slot active' do
      slots = rendered.css('.input-otp__slot')

      expect(rendered.at_css('input#code')['value']).to eq('123')
      expect(slots.map(&:text)).to eq(['1', '2', '3', '', '', ''])
      expect(slots[3]['class']).to include('input-otp__slot--active', 'input-otp__slot--caret')
      expect(rendered.css('.input-otp__slot--active').size).to eq(1)
    end
  end

  context 'with a full value' do
    let(:options) { super().merge(value: '123456') }

    it 'marks the last slot active without a caret' do
      last = rendered.css('.input-otp__slot').last

      expect(last['class']).to include('input-otp__slot--active')
      expect(last['class']).not_to include('input-otp__slot--caret')
    end
  end

  context 'with a custom attribute and id' do
    let(:options) { super().merge(attribute: :otp, id: 'otp-field') }

    it 'uses them for the field, label and hint' do
      expect(rendered).to have_css('input#otp-field[name="otp"]')
      expect(rendered).to have_css('label[for="otp-field"]')
      expect(rendered.at_css('input#otp-field')['aria-describedby']).to eq('otp-field-hint')
      expect(rendered).to have_css('p#otp-field-hint', visible: :all)
    end
  end

  context 'with extra input options' do
    let(:options) { super().merge(inputmode: 'numeric', data: { foo: 'bar' }) }

    it 'passes them to the field' do
      field = rendered.at_css('input#code')

      expect(field['inputmode']).to eq('numeric')
      expect(field['data-foo']).to eq('bar')
    end
  end
end
