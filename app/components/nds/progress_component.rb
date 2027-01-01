# frozen_string_literal: true

module NDS
  # Net-new NDS multi-step header progress (pills; the current step shows only the ring).
  # Renders only in the nds layout (no legacy equivalent — legacy uses
  # StepIndicatorComponent). Emits the design system's documented progress
  # markup: div.progress > .progress__scroll > ol.progress__stepper >
  # li > div.progress__step > span.progress__step-surface, with the DS check
  # (completed) and progress ring (current), and status and substep text in
  # .usa-sr-only. No visible "N / M" counter is rendered beside the pills; on narrow
  # screens a "Step N of M: <name>" summary replaces the clipped pills (see nds/_progress).
  class ProgressComponent < BaseComponent
    attr_reader :steps,
                :current_step,
                :current_substep,
                :substep_count,
                :substep_label,
                :tag_options

    validates :steps, presence: true
    validate :validate_current_step
    validate :validate_substep

    def initialize(
      steps:,
      current_step:,
      label: nil,
      current_substep: nil,
      substep_count: nil,
      substep_label: nil,
      **tag_options
    )
      @steps = steps
      @current_step = current_step.to_i
      @label = label
      @current_substep = current_substep&.to_i
      @substep_count = substep_count&.to_i
      @substep_label = substep_label
      @tag_options = tag_options
    end

    def label
      @label.presence || I18n.t('step_indicator.accessible_label')
    end

    def css_class
      ['progress', *tag_options[:class]]
    end

    def step_options(index)
      {
        class: 'progress__step',
        data: { complete: (true if completed_step?(index)) }.compact,
        aria: { current: ('step' if active_step?(index)) }.compact,
      }
    end

    def show_substep_text?(index)
      active_step?(index) && current_substep.present? && substep_count.present?
    end

    def active_step?(index)
      index == current_step
    end

    def completed_step?(index)
      index < current_step
    end

    # Complete / not-complete for SR (current uses aria-current only).
    def status_sr_text(index)
      return I18n.t('step_indicator.status.complete') if completed_step?(index)
      return if active_step?(index)

      I18n.t('step_indicator.status.not_complete')
    end

    # Ring fill for the current step, in the ring's 100-unit path length.
    def ring_dasharray
      return unless current_substep.present? && substep_count.to_i.positive?

      "#{(current_substep * 100.0 / substep_count).round(1)} 100"
    end

    # Visible "Step 2 of 3: Security" text for narrow screens, where the step list would clip.
    def summary_text
      I18n.t(
        'step_indicator.summary',
        current: current_step + 1,
        total: steps.length,
        step: steps[current_step],
      )
    end

    def substep_sr_text(index)
      return unless show_substep_text?(index)

      I18n.t('step_indicator.substep', current: current_substep, total: substep_count)
    end

    private

    def validate_current_step
      return if steps.blank?
      return if current_step >= 0 && current_step < steps.length

      errors.add(
        :current_step,
        :outside_steps,
        message: 'must reference an existing step',
        type: :outside_steps,
      )
    end

    def validate_substep
      return if current_substep.nil? && substep_count.nil?
      return if current_substep.to_i.between?(1, substep_count.to_i)

      errors.add(
        :current_substep,
        :outside_substeps,
        message: 'must reference an existing substep',
        type: :outside_substeps,
      )
    end
  end
end
