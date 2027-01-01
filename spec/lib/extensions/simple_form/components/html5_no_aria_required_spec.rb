require 'rails_helper'

RSpec.describe SimpleForm::Components::HTML5NoAriaRequired, type: :component do
  include SimpleForm::ActionViewExtensions::FormHelper

  let(:view_context) { vc_test_controller.view_context }
  let(:form_object) { User.new }
  let(:input_options) { {} }

  subject(:doc) do
    html = view_context.simple_form_for(form_object, url: '/') do |f|
      f.input(:uuid, **input_options)
    end
    Nokogiri::HTML5.fragment(html)
  end

  let(:field) { doc.at_css('input#user_uuid') }
  let(:describedby) { field['aria-describedby'].to_s.split }

  it 'does not describe a field without errors' do
    expect(field['aria-describedby']).to be_nil
    expect(field['aria-invalid']).to be_nil
  end

  context 'when the field has an error' do
    before { form_object.errors.add(:uuid, 'Incorrect value') }

    it 'describes the field with the error message under it' do
      error = doc.at_css('.usa-error-message')

      expect(error.text).to eq('Incorrect value')
      expect(describedby).to eq([error['id']])
      expect(field['aria-invalid']).to eq('true')
    end

    context 'with a description of its own' do
      let(:input_options) { { input_html: { aria: { describedby: 'own-hint', invalid: false } } } }

      it 'keeps it and adds the error message' do
        error = doc.at_css('.usa-error-message')

        expect(describedby).to eq(['own-hint', error['id']])
        expect(field['aria-invalid']).to eq('true')
      end
    end

    context 'when the error is not shown' do
      let(:input_options) { { error: false } }

      it 'does not point to a missing element' do
        expect(doc.at_css('.usa-error-message')).to be_nil
        expect(field['aria-describedby']).to be_nil
      end
    end
  end
end
