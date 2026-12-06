# frozen_string_literal: true

module Idv
  # Lets a person who failed phone matching at a stepdown-eligible service provider continue to it
  # unverified instead of retrying, the same as stepping down after their last failed attempt.
  class PhoneStepdownController < ApplicationController
    include Idv::AvailabilityConcern
    include IdvStepConcern
    include IdvResolutionStepdownConcern

    before_action :confirm_phone_stepdown_available

    def create
      analytics.idv_phone_stepdown_submitted(stepdown_attempts: idv_session.stepdown_attempts.to_i)
      handle_identity_resolution_stepdown
    end

    private

    # Only after a failed phone attempt: verify info passed (which resets the stepdown counter),
    # a phone was submitted and failed, and no phone or mail address check has succeeded since.
    def confirm_phone_stepdown_available
      return if identity_resolution_stepdown_eligible? &&
                idv_session.verify_info_step_complete? &&
                idv_session.previous_phone_step_params.present? &&
                idv_session.stepdown_attempts.to_i.positive? &&
                !idv_session.address_mechanism_chosen?

      redirect_to idv_phone_url
    end
  end
end
