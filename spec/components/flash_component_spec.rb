require 'rails_helper'

RSpec.describe FlashComponent, type: :component do
  let(:flash) { {} }

  let(:nds_layout) { false }

  subject(:rendered) { render_inline FlashComponent.new(flash:) }

  before do
    allow_any_instance_of(FlashComponent).to receive(:nds_layout?).and_return(nds_layout)
  end

  context 'flash key, but not message, is present' do
    let(:flash) { { 'error' => '' } }

    it 'renders nothing' do
      expect(rendered).not_to have_selector('div[role="alert"]')
    end
  end

  context 'key and value are present' do
    let(:flash) { { 'error' => 'an error' } }

    it 'renders a flash message' do
      expect(rendered).to have_selector('div[role="alert"]')
    end
  end

  context 'spacing' do
    let(:flash) { { 'error' => 'an error' } }

    it 'adds the legacy bottom margin' do
      expect(rendered).to have_css('.usa-alert.margin-bottom-4')
    end

    context 'in the nds layout' do
      let(:nds_layout) { true }

      it 'leaves spacing to the page stack' do
        expect(rendered).to have_css('.usa-alert')
        expect(rendered).not_to have_css('.margin-bottom-4')
      end
    end
  end

  context 'alert flash type' do
    let(:flash) { { 'alert' => 'an error' } }

    it 'renders normalized flash keys' do
      expect(rendered).to have_selector('div[role="alert"]')
    end
  end

  context 'unknown flash keys' do
    let(:flash) { { 'nonsense' => 'an error' } }

    it 'renders nothing' do
      expect(rendered).not_to have_selector('div[role="alert"]')
    end
  end

  describe '#title_for' do
    let(:flash) { { 'success' => 'Added', 'success_title' => 'Method added' } }

    it 'returns the success title only for success alerts' do
      component = FlashComponent.new(flash:)

      expect(component.title_for(:success)).to eq('Method added')
      expect(component.title_for(:error)).to be_nil
    end

    it 'does not render the title key as its own alert' do
      expect(rendered).to have_selector('.usa-alert', count: 1)
    end
  end
end
