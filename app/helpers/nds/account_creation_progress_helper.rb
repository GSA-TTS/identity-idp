# frozen_string_literal: true

module NDS
  # View helper that renders the NDS account-creation header progress stepper.
  # Available to all views; not yet called by any page. A consuming page opts
  # in by setting content_for(:nds_header_progress) with this helper's output.
  module AccountCreationProgressHelper
    def nds_account_creation_progress(step:, substep: nil)
      render NDS::ProgressComponent.new(
        **NDS::AccountCreationSteps.progress_args(step:, substep:),
      )
    end

    # Whether the current IdV step is part of the in-person proofing flow. The
    # Verify In Person screens in Figma have no progress stepper, so NDS views
    # shared by both flows (SSN, phone, OTP, password, personal key) skip it
    # there. Pass a page's own steps, or omit them to read the controller's
    # `step_indicator_steps` helper (Idv::StepIndicatorConcern) when present.
    def nds_in_person_proofing_steps?(steps = nil)
      steps ||= step_indicator_steps if respond_to?(:step_indicator_steps)
      steps == Idv::StepIndicatorConcern::STEP_INDICATOR_STEPS_IPP
    end
  end
end
