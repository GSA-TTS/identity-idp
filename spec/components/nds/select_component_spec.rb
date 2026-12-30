require 'rails_helper'

RSpec.describe NDS::SelectComponent, type: :component do
  let(:view_context) { vc_test_controller.view_context }
  let(:form) do
    ActionView::Helpers::FormBuilder.new(:preview, nil, view_context, {})
  end
  let(:options) { {} }

  subject(:rendered) do
    render_inline NDS::SelectComponent.new(
      form:,
      attribute: :state,
      label: 'State',
      choices: [%w[Virginia VA], %w[Maryland MD]],
      prompt: '- Select -',
      **options,
    )
  end

  it 'renders the DS floating select markup around the native select' do
    expect(rendered).to have_css(
      '.usa-form-group[data-nds-floating-select] > label.usa-label[for="preview_state"]',
      text: 'State',
    )
    expect(rendered).to have_css(
      '[data-nds-floating-select] > .usa-combo-box[data-select-only][data-placeholder=" "] > ' \
      'select.usa-select#preview_state[name="preview[state]"]',
    )
    # The pack floats the label; without JavaScript the label stays above the native select.
    expect(rendered).not_to have_css('.usa-input-group--floating')
    expect(rendered).to have_css('option[value=""]', text: '- Select -')
    expect(rendered).not_to have_css('.usa-form-group--error')
  end

  it 'enqueues the nds-select pack' do
    allow_any_instance_of(ApplicationController).to receive(:view_context).and_return(view_context)
    expect(view_context).to receive(:javascript_packs_tag_once).with(
      'nds-select',
      preload_links_header: false,
    )

    rendered
  end

  context 'with a selection, extra classes and select attributes' do
    let(:options) do
      { selected: 'MD', class: 'address-state-selector', required: true, autocomplete: 'off' }
    end

    it 'passes them to the select' do
      select = rendered.css('select').first

      expect(select['class']).to eq('usa-select address-state-selector')
      expect(select['required']).to be_present
      expect(select['autocomplete']).to eq('off')
      expect(rendered).to have_css('option[value="MD"][selected]')
    end
  end

  context 'with a hint and an error' do
    let(:options) { { hint: 'The state on your ID', error_message: 'Select a state' } }

    it 'describes the select by the hint and error and marks it invalid' do
      select = rendered.css('select').first

      expect(select['aria-describedby']).to eq('preview_state_hint preview_state_error')
      expect(select['aria-invalid']).to eq('true')
      expect(rendered).to have_css('p.usa-hint#preview_state_hint', text: 'The state on your ID')
      expect(rendered).to have_css(
        'p.usa-error-message#preview_state_error',
        text: 'Select a state',
      )
      expect(rendered).to have_css('.usa-form-group.usa-form-group--error')
    end
  end
end
