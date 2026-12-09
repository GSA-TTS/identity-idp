require 'rails_helper'

RSpec.describe NDS::PivCacSetupStepsComponent, type: :component do
  let(:mobile) { false }

  let(:view_context) { vc_test_controller.view_context }
  let(:form) { SimpleForm::FormBuilder.new('', nil, view_context, {}) }

  subject(:rendered) { render_inline(described_class.new(form:, mobile:)) }

  it 'renders the three numbered setup steps' do
    expect(rendered).to have_css('ol.setup-steps > li .card', count: 3)
    expect(rendered).to have_css(
      '.setup-steps__heading[start="3"] li',
      text: t('nds.piv_cac_setup.step_3'),
    )
    expect(rendered).to have_css('.card__description', text: t('nds.piv_cac_setup.step_3_info'))
  end

  it 'renders the required nickname input in the first step' do
    expect(rendered).to have_css('li:first-child input#name[required][maxlength="20"]')
  end

  it 'renders the described desktop animation' do
    expect(rendered).to have_css(
      ".animated-media video[aria-label='#{t('nds.piv_cac_setup.animation_alt')}']" \
        "[src*='piv_cac_animation-']",
    )
  end

  context 'on a mobile device' do
    let(:mobile) { true }

    it 'renders the mobile animation and poster' do
      expect(rendered).to have_css(
        'video[src*="piv_cac_animation_mobile"][poster*="piv_cac_poster_mobile"]',
      )
    end
  end
end
