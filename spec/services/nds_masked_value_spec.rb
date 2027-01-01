require 'rails_helper'

RSpec.describe NDSMaskedValue do
  describe '.phone' do
    it 'masks a US number with bullets after the country code' do
      expect(described_class.phone('+1 415-555-0101')).to eq('+1 •••-•••-0101')
    end

    it 'keeps international grouping' do
      expect(described_class.phone('+44 20 7946 0958')).to eq('+44 •• •••• 0958')
    end

    it 'returns nil for a blank phone' do
      expect(described_class.phone(nil)).to be_nil
    end
  end

  describe '.ssn' do
    it 'shows the last four digits' do
      expect(described_class.ssn('900123456')).to eq('•••-••-3456')
    end
  end

  describe '.phone_html' do
    it 'hides the bullets from screen readers and reads the last four digits' do
      html = Nokogiri::HTML.fragment(described_class.phone_html('+1 415-555-0101'))

      expect(html.at_css('[aria-hidden="true"]').text).to eq('+1 •••-•••-0101')
      expect(html.at_css('.usa-sr-only').text).to eq(
        I18n.t('nds.masked_value.phone_label', last_four: '0101'),
      )
    end
  end

  describe '.hidden_html' do
    it 'replaces asterisks with bullets' do
      html = Nokogiri::HTML.fragment(described_class.hidden_html('***-**-****'))

      expect(html.at_css('[aria-hidden="true"]').text).to eq('•••-••-••••')
      expect(html.at_css('.usa-sr-only').text).to eq(I18n.t('nds.masked_value.hidden_label'))
    end
  end
end
