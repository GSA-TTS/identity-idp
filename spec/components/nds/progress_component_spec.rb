require 'rails_helper'

RSpec.describe NDS::ProgressComponent, type: :component do
  let(:steps) { %w[Create\ account Secure Connect] }

  def render_progress(**opts)
    render_inline(NDS::ProgressComponent.new(steps:, current_step: 1, **opts))
  end

  it 'renders the design system progress markup' do
    rendered = render_progress
    expect(rendered).to have_css('div.progress')
    expect(rendered).not_to have_css('nds-progress')
    expect(rendered).to have_css(
      '.progress__scroll > ol.progress__stepper > li > div.progress__step',
      count: 3,
    )
    expect(rendered).to have_css('.progress__step > .progress__step-surface', count: 3)
    expect(rendered).to have_css('.progress__step-surface > .progress__step-label', count: 3)
    expect(rendered.css('.progress__step-surface').map { |s| s.text.squish }).to eq(
      ['Create account Completed', 'Secure', 'Connect Not completed'],
    )
  end

  it 'renders the design system progress ring on the active step' do
    rendered = render_progress(current_step: 1)
    expect(rendered).to have_css(
      '.progress__step[aria-current="step"] > .progress__step-surface > ' \
      'svg.progress__ring[aria-hidden="true"] > circle.progress__ring-fill',
    )
    expect(rendered).to have_css('svg.progress__ring', count: 1)
  end

  it 'fills the active ring by substep progress' do
    rendered = render_progress(current_substep: 3, substep_count: 12)
    expect(rendered).to have_css('circle.progress__ring-fill[stroke-dasharray="25.0 100"]')
  end

  it 'leaves the ring at the design system default fill without substeps' do
    rendered = render_progress
    expect(rendered).to have_css('circle.progress__ring-fill')
    expect(rendered).not_to have_css('circle.progress__ring-fill[stroke-dasharray]')
  end

  it 'marks the active step with aria-current=step' do
    rendered = render_progress(current_step: 1)
    active = rendered.css('.progress__step[aria-current="step"]')
    expect(active.length).to eq(1)
    expect(active.first).to have_text('Secure')
  end

  it 'marks completed steps with data-complete=true and a check icon' do
    rendered = render_progress(current_step: 2)
    complete = rendered.css('.progress__step[data-complete="true"]')
    expect(complete.length).to eq(2) # steps 0 and 1
    expect(rendered).to have_css(
      '.progress__step[data-complete="true"] span.progress__step-check.usa-icon > svg.usa-icon',
      count: 2,
    )
  end

  it 'does not mark future steps complete or current' do
    rendered = render_progress(current_step: 0)
    expect(rendered).not_to have_css('.progress__step[data-complete="true"]')
    expect(rendered.css('.progress__step[aria-current="step"]').length).to eq(1)
  end

  it 'renders substep text for screen readers on the active step when substeps given' do
    rendered = render_progress(current_step: 1, current_substep: 2, substep_count: 4)
    expect(rendered).to have_css(
      '.progress__step[aria-current="step"] .usa-sr-only',
      text: t('step_indicator.substep', current: 2, total: 4),
    )
  end

  it 'renders status + substep text in usa-sr-only inside the step surface' do
    rendered = render_progress(current_step: 1, current_substep: 2, substep_count: 4)
    expect(rendered).to have_css(
      '.progress__step-surface > span.usa-sr-only',
      text: 'Substep 2 of 4',
    )
    expect(rendered).not_to have_css('.sr-only')
  end

  it 'uses the given aria label' do
    rendered = render_progress(label: 'Custom label')
    expect(rendered).to have_css('ol.progress__stepper[aria-label="Custom label"]')
  end

  it 'emits the progress, progress__step, and usa-sr-only classes' do
    rendered = render_progress(current_step: 1, current_substep: 1, substep_count: 3)
    expect(rendered).to have_css('div.progress')
    expect(rendered).to have_css('.progress__step')
    expect(rendered).to have_css('span.usa-sr-only')
  end

  it 'validates steps presence' do
    expect do
      render_inline(NDS::ProgressComponent.new(steps: [], current_step: 0))
    end.to raise_error(ActiveModel::ValidationError)
  end

  it 'validates current_step is within steps' do
    expect do
      render_inline(NDS::ProgressComponent.new(steps:, current_step: 9))
    end.to raise_error(ActiveModel::ValidationError)
  end

  it 'validates substep is within range' do
    expect do
      render_inline(
        NDS::ProgressComponent.new(steps:, current_step: 1, current_substep: 9, substep_count: 4),
      )
    end.to raise_error(ActiveModel::ValidationError)
  end

  it 'enqueues the DS progress behavior sidecar script' do
    expect(NDS::ProgressComponent.scripts).to include('progress_component')
  end

  it 'renders a narrow-screen step summary hidden from screen readers' do
    rendered = render_progress(current_step: 1)
    expect(rendered).to have_css(
      '.progress > p.progress__summary[aria-hidden="true"]',
      text: I18n.t('step_indicator.summary', current: 2, total: 3, step: 'Secure'),
    )
    expect(rendered.css('.progress__summary').text.squish).to eq('Step 2 of 3: Secure')
  end

  it 'keeps the full step list for screen readers alongside the summary' do
    rendered = render_progress(current_step: 0)
    expect(rendered).to have_css('.progress__summary', text: 'Step 1 of 3: Create account')
    expect(rendered).to have_css('ol.progress__stepper[aria-label] > li', count: 3)
    expect(rendered).not_to have_css('ol.progress__stepper[aria-hidden]')
  end

  it 'never renders a visible counter but keeps the SR substep text' do
    rendered = render_inline(
      NDS::ProgressComponent.new(
        steps: %w[A B C],
        current_step: 0,
        current_substep: 1,
        substep_count: 2,
      ),
    )
    expect(rendered).not_to have_css('.progress__step-counter')
    expect(rendered).to have_css(
      '.progress__step[aria-current="step"] .usa-sr-only',
      text: I18n.t('step_indicator.substep', current: 1, total: 2),
    )
  end
end
