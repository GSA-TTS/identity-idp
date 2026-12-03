require 'rails_helper'

RSpec.describe NDS::AccountCreationProgressHelper, type: :helper do
  before do
    allow_any_instance_of(BaseComponent).to receive(:nds_bucket?).and_return(true)
  end

  it 'renders the account step without a visible counter but keeps the substep for SR' do
    rendered = Capybara.string(helper.nds_account_creation_progress(step: :account, substep: 1))
    expect(rendered).to have_css('nds-progress.progress')
    expect(rendered).to have_css('.progress__step', count: 3)
    expect(rendered).not_to have_css('.progress__step-counter')
    expect(rendered).to have_css(
      '.progress__step[aria-current="step"] .sr-only',
      text: I18n.t('step_indicator.substep', current: 1, total: 2),
    )
  end

  it 'keeps the visible counter on the verification step' do
    rendered = Capybara.string(
      helper.nds_account_creation_progress(
        step: :verification,
        substep: 3,
      ),
    )
    expect(rendered).to have_css(
      '.progress__step[aria-current="step"] .progress__step-counter',
      text: '3 / 12',
    )
  end

  it 'renders the security step without a substep counter' do
    rendered = Capybara.string(helper.nds_account_creation_progress(step: :security))
    active = rendered.find('.progress__step[aria-current="step"]')
    expect(active).to have_text(I18n.t('step_indicator.flows.account_creation.security'))
    expect(rendered).not_to have_css('.progress__step-counter')
  end
end
