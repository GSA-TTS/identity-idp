require 'rails_helper'

RSpec.describe NDS::AgencySealComponent, type: :component do
  let(:options) { {} }

  subject(:rendered) { render_inline(described_class.new(src: '/seal.svg', **options)) }

  it 'renders a 48px seal with a decorative image by default' do
    expect(rendered).to have_css(
      'span.agency-seal.agency-seal--48 > img.agency-seal__image[alt=""][width="48"]',
    )
  end

  it 'hides the decorative image from assistive technology' do
    expect(rendered).to have_css('img.agency-seal__image[alt=""][aria-hidden="true"]')
  end

  context 'with a size, alt and class' do
    let(:options) { { size: 24, alt: 'Department of State', class: 'extra' } }

    it 'renders them' do
      expect(rendered).to have_css(
        '.agency-seal.agency-seal--24.extra ' \
          '> img[alt="Department of State"][width="24"]',
      )
      expect(rendered).not_to have_css('img[aria-hidden]')
    end
  end

  context 'with the hero size' do
    let(:options) { { size: :hero } }

    it 'renders a 100px image' do
      expect(rendered).to have_css('.agency-seal--hero > img[width="100"][height="100"]')
    end
  end

  it 'rejects sizes the design system does not define' do
    expect { described_class.new(src: '/seal.svg', size: 64) }.to raise_error(ArgumentError)
  end
end
