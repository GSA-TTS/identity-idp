require 'rails_helper'

RSpec.describe NDS::SpinnerButtonComponent, type: :component do
  let(:options) { {} }

  subject(:rendered) do
    render_inline NDS::SpinnerButtonComponent.new(**options).with_content('Continue')
  end

  before do
    allow_any_instance_of(ButtonComponent).to receive(:nds_bucket?).and_return(true)
  end

  it 'reuses the legacy spinner button script' do
    expect(described_class.scripts).to eq(SpinnerButtonComponent.scripts)
  end

  it 'renders a design system button inside lg-spinner-button' do
    expect(rendered).to have_css('lg-spinner-button > button.usa-button[type="button"]')
    expect(rendered).not_to have_css('.usa-button--big, .usa-button--wide')
  end

  it 'renders a hidden spinner and the label the element toggles' do
    expect(rendered).to have_css(
      'button .nds-spinner[aria-hidden="true"][hidden]',
      visible: :all,
    )
    expect(rendered).to have_css('button [data-spinner-label]', text: 'Continue')
  end

  it 'renders the default long wait duration and no spin-on-click' do
    element = rendered.at_css('lg-spinner-button')

    expect(element['long-wait-duration-ms']).to eq(
      SpinnerButtonComponent::DEFAULT_LONG_WAIT_DURATION.in_milliseconds.to_s,
    )
    expect(element['spin-on-click']).to be_nil
  end

  it 'does not render a status region without an action message' do
    expect(rendered).not_to have_css('[role="status"]', visible: :all)
  end

  context 'with an action message' do
    let(:options) { { action_message: 'Verifying…' } }

    it 'renders a screen-reader-only status region for the message' do
      expect(rendered).to have_css(
        'lg-spinner-button > .usa-sr-only[role="status"][data-message="Verifying…"]',
        visible: :all,
      )
    end
  end

  context 'with spin_on_click and a custom long wait duration' do
    let(:options) { { spin_on_click: true, long_wait_duration: 5.seconds } }

    it 'passes them to the element' do
      element = rendered.at_css('lg-spinner-button')

      expect(element['spin-on-click']).to eq('true')
      expect(element['long-wait-duration-ms']).to eq('5000')
    end
  end

  context 'with wrapper options' do
    let(:options) { { wrapper_options: { class: 'margin-top-2', data: { foo: 'bar' } } } }

    it 'applies them to the element' do
      expect(rendered).to have_css('lg-spinner-button.margin-top-2[data-foo="bar"]')
    end
  end

  context 'with button options' do
    let(:options) { { variant: :secondary, type: :submit, data: { bar: 'baz' } } }

    it 'passes them to the button' do
      expect(rendered).to have_css(
        'lg-spinner-button > button.usa-button.usa-button--secondary' \
        '[type="submit"][data-bar="baz"]',
      )
    end
  end

  context 'with legacy boolean button options' do
    let(:options) { { big: true, wide: true, outline: true } }

    it 'does not leak them into the button attributes' do
      button = rendered.at_css('button')

      expect(button['big']).to be_nil
      expect(button['wide']).to be_nil
      expect(button['outline']).to be_nil
    end
  end
end
