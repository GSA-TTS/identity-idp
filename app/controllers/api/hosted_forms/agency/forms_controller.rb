# frozen_string_literal: true

module Api
  module HostedForms
    module Agency
      # The Partner Portal publishes a version of an agency's form here, or retires the form.
      class FormsController < ApplicationController
        include HostedFormsAgencyConcern

        before_action :require_partner_portal

        def update
          result = HostedFormPublishForm.new(
            agency:,
            uuid: params[:id],
            version: version_params,
            retired: params[:retired],
          ).submit

          analytics.hosted_form_published(**result)
          if result.success?
            render json: { id: params[:id], version: result.extra[:form_version] }
          else
            render_error('invalid', :unprocessable_content, errors: result.errors)
          end
        end

        private

        def version_params
          version = params.permit(
            version: [
              :number, :definition, :acr_values, :retention_days, :sign_in_again, { prefill: [] }
            ],
          )[:version]
          # A list of versions gets through permit as a list.
          version if version.is_a?(ActionController::Parameters)
        end
      end
    end
  end
end
