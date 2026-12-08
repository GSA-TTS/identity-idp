# frozen_string_literal: true

module Idv
  module Incode
    class ErrorsController < ApplicationController
      include Idv::AvailabilityConcern
      include IdvStepConcern
      include StepIndicatorConcern
      include RenderConditionConcern

      check_or_render_not_found -> { IdentityConfig.store.incode_enabled }

      before_action :confirm_not_rate_limited
      before_action :confirm_step_allowed

      def show
        @remaining_submit_attempts = rate_limiter.remaining_count
        @try_again_path = idv_incode_document_capture_path
        @step_indicator_steps = step_indicator_steps
      end

      def self.step_info
        Idv::StepInfo.new(
          key: :incode_errors,
          controller: self,
          action: :show,
          next_steps: [FlowPolicy::FINAL],
          preconditions: ->(idv_session:, user:) { true },
          undo_step: ->(idv_session:, user:) {},
        )
      end

      private

      def rate_limiter
        @rate_limiter ||= RateLimiter.new(
          user: current_user,
          rate_limit_type: :idv_doc_auth,
        )
      end
    end
  end
end
