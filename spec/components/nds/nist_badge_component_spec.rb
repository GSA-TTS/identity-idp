require 'rails_helper'

RSpec.describe NDS::NistBadgeComponent, type: :component do
  before { render_inline(described_class.new) }

  it 'renders the decorative seal with visible copy' do
    expect(page).to have_css(
      '.nist-badge > img.nist-badge__seal[src*="nist-badge/nist-seal"][alt=""]',
    )
    expect(page).to have_css(
      '.nist-badge__copy > p.nist-badge__title',
      text: t('nds.nist_badge.title'),
    )
    expect(page).to have_css(
      '.nist-badge__copy > p.nist-badge__subtitle',
      text: t('nds.nist_badge.subtitle'),
    )
  end
end
