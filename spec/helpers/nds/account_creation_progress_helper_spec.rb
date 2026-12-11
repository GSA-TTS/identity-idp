require 'rails_helper'

RSpec.describe NDS::AccountCreationProgressHelper, type: :helper do
  before do
    allow_any_instance_of(BaseComponent).to receive(:nds_bucket?).and_return(true)
  end

  it 'renders the account step without a visible counter but keeps the substep for SR' do
    rendered = Capybara.string(helper.nds_account_creation_progress(step: :account, substep: 1))
    expect(rendered).to have_css('div.progress')
    expect(rendered).to have_css('.progress__step', count: 3)
    expect(rendered).not_to have_css('.progress__step-counter')
    expect(rendered).to have_css(
      '.progress__step[aria-current="step"] .usa-sr-only',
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
      '.progress__step[aria-current="step"] .usa-sr-only',
      text: t('step_indicator.substep', current: 3, total: 12),
    )
  end

  it 'renders the security step without a substep counter' do
    rendered = Capybara.string(helper.nds_account_creation_progress(step: :security))
    active = rendered.find('.progress__step[aria-current="step"]')
    expect(active).to have_text(I18n.t('step_indicator.flows.account_creation.security'))
    expect(rendered).not_to have_css('.progress__step-counter')
  end

  describe '#nds_in_person_proofing_steps?' do
    it 'is true for the in-person step indicator steps' do
      expect(
        helper.nds_in_person_proofing_steps?(Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS_IPP),
      ).to eq(true)
    end

    it 'is false for the remote step indicator steps' do
      expect(
        helper.nds_in_person_proofing_steps?(Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS),
      ).to eq(false)
    end

    it 'reads the step_indicator_steps helper when no steps are given' do
      helper.define_singleton_method(:step_indicator_steps) do
        Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS_IPP
      end
      expect(helper.nds_in_person_proofing_steps?).to eq(true)
    end

    it 'is false without steps or a step_indicator_steps helper' do
      expect(helper.nds_in_person_proofing_steps?).to eq(false)
    end
  end
end
