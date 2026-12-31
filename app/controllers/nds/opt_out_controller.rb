# frozen_string_literal: true

module NDS
  class OptOutController < ApplicationController
    def create
      previous_bucket = cookies[:nds_layout] || 'legacy'

      cookies.permanent[:nds_layout] = { value: 'opt_out', httponly: true }
      cookies.delete(:ui_test_bucket)
      AbTestAssignment.opt_out!(
        experiment: AbTests::UI_REFRESH.experiment,
        discriminator: ui_experiment_uuid,
      )

      analytics.nds_look_and_feel_opted_out(previous_bucket:)

      redirect_back(fallback_location: root_url, allow_other_host: false)
    end
  end
end
