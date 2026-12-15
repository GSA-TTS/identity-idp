# frozen_string_literal: true

module NDS
  # Account-creation step model for the NDS header progress stepper (renders
  # only in the nds layout). Analog of Idv::StepIndicatorConcern, but a plain
  # value module with no controller wiring: views pass their step and substep
  # (a VERIFICATION_SUBSTEPS name for the verification step).
  # Account has 2 substeps (enter-email 1/2, verify-email 2/2); Security is
  # create-password; Verification is identity verification.
  module AccountCreationSteps
    STEPS = [
      { name: :account },
      { name: :security },
      { name: :verification },
    ].freeze

    SUBSTEP_COUNTS = { account: 2, security: 2, verification: 12 }.freeze

    # Verification substeps in flow order, so the ring only moves forward. Error
    # and status pages use the substep they belong to. Alternatives share a slot:
    # the letter request takes the phone slot, and a letter on the way or a
    # fraud review call takes the personal key slot.
    VERIFICATION_SUBSTEPS = {
      welcome: 1,
      choose_id_type: 2,
      how_to_verify: 3,
      document_capture: 4,
      ssn: 5,
      address: 6,
      verify_info: 7,
      phone: 8,
      otp: 9,
      enter_password: 10,
      personal_key: 11,
      complete: 12,
    }.freeze

    # Idv::StepIndicatorConcern step names mapped to their verification substep.
    # In-person steps have no stepper, so they aren't listed.
    STEP_INDICATOR_SUBSTEPS = {
      getting_started: :welcome,
      verify_id: :document_capture,
      verify_info: :verify_info,
      verify_phone: :phone,
      verify_address: :phone,
      re_enter_password: :enter_password,
      secure_account: :personal_key,
    }.freeze

    module_function

    def steps
      STEPS
    end

    def labels
      STEPS.map { |step| I18n.t("step_indicator.flows.account_creation.#{step[:name]}") }
    end

    def index_for(step)
      STEPS.index { |candidate| candidate[:name] == step.to_sym } ||
        raise(ArgumentError, "unknown account creation step: #{step}")
    end

    # Builds the keyword args for NDS::ProgressComponent for the given step.
    def progress_args(step:, substep: nil)
      name = step.to_sym
      args = { steps: labels, current_step: index_for(name) }
      count = SUBSTEP_COUNTS[name]
      if substep && count
        args[:current_substep] = substep_number(name, substep)
        args[:substep_count] = count
      end
      args
    end

    # The verification substep name for an IdV step indicator step, or nil.
    def verification_substep_for(step_indicator_step)
      STEP_INDICATOR_SUBSTEPS[step_indicator_step&.to_sym]
    end

    def substep_number(step, substep)
      return substep if substep.is_a?(Integer)
      (step == :verification && VERIFICATION_SUBSTEPS[substep.to_sym]) ||
        raise(ArgumentError, "unknown #{step} substep: #{substep}")
    end
  end
end
