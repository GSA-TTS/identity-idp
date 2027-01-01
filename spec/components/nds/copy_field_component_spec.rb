require 'rails_helper'

RSpec.describe NDS::CopyFieldComponent, type: :component do
  let(:options) do
    {
      id: 'personal-key',
      label: 'Personal key',
      value: 'ABCD1234EFGH5678',
      toast_message: 'Copied',
    }
  end

  subject(:rendered) { render_inline NDS::CopyFieldComponent.new(**options) }

  it 'wraps the field in a clipboard button that copies the value' do
    expect(rendered).to have_css(
      'lg-clipboard-button[data-nds-copy][clipboard-text="ABCD1234EFGH5678"]',
    )
  end

  it 'renders a read-only textarea under its visible label' do
    field = rendered.at_css('.nds-copy-field .usa-input__shell textarea#personal-key.usa-input')

    expect(field['readonly']).to eq('readonly')
    expect(field['rows']).to eq('2')
    expect(field['placeholder']).to be_nil
    expect(field.text).to eq('ABCD1234EFGH5678')
    expect(rendered).to have_css(
      '.nds-copy-field > label.usa-input__label--visible:first-child[for="personal-key"]',
      text: 'Personal key',
    )
    expect(rendered).not_to have_css('.usa-input-group--floating')
  end

  it 'renders an icon-only copy button with an accessible name that controls the field' do
    button = rendered.at_css('button.usa-input__toggle[type="button"]')

    expect(button['aria-label']).to eq(t('components.clipboard_button.label'))
    expect(button['aria-controls']).to eq('personal-key')
    expect(rendered).to have_css(
      'button.usa-input__toggle .clipboard-label[aria-hidden="true"] svg',
    )
  end

  it 'renders the confirmation toast inside a template' do
    toast = rendered.at_css('template[data-copy-toast]').inner_html

    expect(toast).to include('lg-toast')
    expect(toast).to include('Copied')
  end

  context 'with a display value' do
    let(:options) { super().merge(display_value: 'ABCD-1234-EFGH-5678') }

    it 'shows the display value but copies the raw value' do
      expect(rendered.at_css('textarea').text).to eq('ABCD-1234-EFGH-5678')
      expect(rendered).to have_css('lg-clipboard-button[clipboard-text="ABCD1234EFGH5678"]')
    end
  end

  context 'with custom rows' do
    let(:options) { super().merge(rows: 4) }

    it 'sets the textarea rows' do
      expect(rendered.at_css('textarea')['rows']).to eq('4')
    end
  end

  context 'without a description' do
    it 'does not reference or render a description' do
      expect(rendered.at_css('textarea')['aria-describedby']).to be_nil
      expect(rendered).not_to have_css('#personal-key-description', visible: :all)
    end
  end

  context 'with a description' do
    let(:options) { super().merge(description: 'Store it somewhere safe') }

    it 'describes the field with a screen-reader-only description' do
      expect(rendered.at_css('textarea')['aria-describedby']).to eq('personal-key-description')
      expect(rendered).to have_css(
        'span#personal-key-description.usa-sr-only',
        text: 'Store it somewhere safe',
        visible: :all,
      )
    end
  end
end
