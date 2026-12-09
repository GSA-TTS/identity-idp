require 'rails_helper'

RSpec.describe NDS::PersonalKeyComponent, type: :component do
  let(:code) { '0193-0039-4739-9920' }
  let(:generated_at) { Time.zone.parse('2026-12-08') }

  subject(:rendered) { render_inline described_class.new(code:, generated_at:) }

  it 'renders the generated-on date, the grouped key and the code actions' do
    expect(rendered).to have_css(
      '.personal-key[data-personal-key] .personal-key-display__meta',
      text: t(
        'nds.personal_key.generated_on',
        date: I18n.l(generated_at, format: I18n.t('time.formats.event_date')),
      ),
    )
    expect(rendered).to have_css(
      '.personal-key-display__code code',
      text: '0193 - 0039 - 4739 - 9920',
    )
    expect(rendered).to have_css('.personal-key-display__word', count: 4)
    expect(rendered).to have_css('.personal-key-display .code-actions')
  end

  it 'labels the key for screen readers and hides the separators from them' do
    expect(rendered).to have_css(
      'code .usa-sr-only',
      text: "#{t('forms.personal_key.confirmation_label')}:",
    )
    expect(rendered).to have_css('code span[aria-hidden="true"]', text: '-', count: 3)
    expect(rendered).not_to have_css('code[aria-label]')
  end
end
