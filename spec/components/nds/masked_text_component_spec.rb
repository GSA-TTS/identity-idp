require 'rails_helper'

RSpec.describe NDS::MaskedTextComponent, type: :component do
  let(:ssn) { '900-12-3456' }

  subject(:rendered) { render_inline(NDS::MaskedTextComponent.new(ssn:)) }

  it 'renders the design system toggleable masked-text markup' do
    expect(rendered).to have_css('span.masked-text.masked-text--toggleable')
    expect(rendered).to have_css(
      '.masked-text > span.masked-text__value.masked-text__value--numeric',
    )
    expect(rendered).not_to have_css('[data-nds-masked], .nds-masked, button')
  end

  it 'conceals all but the last four digits with masked digit placeholders' do
    concealed = rendered.css('.masked-text__concealed').first
    expect(concealed.css('[aria-hidden="true"]').text).to eq('•••-••-3456')
    expect(concealed.css('.masked-text__digit').length).to eq(5)
    expect(concealed.css('.usa-sr-only').text).to eq(
      t('idv.accessible_labels.masked_ssn', first_number: '9', last_number: '6'),
    )
  end

  it 'renders the full formatted SSN as the revealed value' do
    revealed = rendered.css('.masked-text__revealed').first
    expect(revealed.text).to eq('900-12-3456')
    expect(revealed.css('.masked-text__digit').length).to eq(5)
  end

  it 'reveals with a CSS-only checkbox toggle wired to the value' do
    value_id = rendered.css('.masked-text__value').first['id']
    toggle = rendered.css('input.masked-text__toggle.usa-sr-only[type=checkbox]').first
    expect(toggle['aria-controls']).to eq(value_id)
    label = rendered.css("label.masked-text__icon-toggle[for='#{toggle['id']}']").first
    expect(label.css('.usa-sr-only').text).to eq(t('forms.ssn.show'))
  end

  it 'shows the Figma not-visible icon while masked and visible icon while revealed' do
    expect(rendered).to have_css(
      "svg.usa-icon.masked-text__icon.masked-text__icon--masked " \
        "#{nds_sprite_icon_path('not-visible-hide')}",
      visible: :all,
    )
    expect(rendered).to have_css(
      "svg.usa-icon.masked-text__icon.masked-text__icon--revealed " \
        "#{nds_sprite_icon_path('visible-show')}",
      visible: :all,
    )
  end
end
