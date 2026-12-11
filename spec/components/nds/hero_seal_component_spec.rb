require 'rails_helper'

RSpec.describe NDS::HeroSealComponent, type: :component do
  let(:agency) { build(:agency, name: 'Department of State') }
  let(:service_provider) { build(:service_provider, logo: 'DOS.svg', agency:) }
  let(:options) { {} }

  subject(:rendered) { render_inline(described_class.new(service_provider:, **options)) }

  it 'renders the borderless hero seal and the agency name' do
    expect(rendered).to have_css('.agency-seal.agency-seal--hero img[alt=""]')
    expect(rendered).not_to have_css('.agency-seal--bordered')
    expect(rendered).to have_css('.copy--centered .text-body-emphasis', text: 'Department of State')
  end

  context 'with a seal class' do
    let(:options) { { class: 'auth-entry__seal' } }

    it 'adds the class to the seal' do
      expect(rendered).to have_css('.agency-seal.agency-seal--hero.auth-entry__seal')
    end
  end

  context 'with the agency name hidden' do
    let(:options) { { show_agency_name: false } }

    it 'renders only the seal' do
      expect(rendered).to have_css('.agency-seal.agency-seal--hero')
      expect(rendered).not_to have_css('.text-body-emphasis')
    end
  end

  context 'without an agency' do
    let(:agency) { nil }

    it 'renders only the seal' do
      expect(rendered).to have_css('.agency-seal')
      expect(rendered).not_to have_css('.text-body-emphasis')
    end
  end

  context 'without a logo' do
    let(:service_provider) { build(:service_provider, logo: nil, agency:) }

    it 'renders nothing' do
      expect(rendered.to_html).to be_empty
    end
  end
end
