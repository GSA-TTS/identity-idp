# frozen_string_literal: true

module Api
  module Internal
    module App
      # Who can act for the signed-in person, and for whom they can act.
      class RepresentativeGrantsController < ApplicationController
        include CsrfTokenConcern
        include RenderConditionConcern
        include ReauthenticationRequiredConcern
        include RepresentativeGrantsConcern

        check_or_render_not_found -> { IdentityConfig.store.representatives_enabled }

        before_action :require_sign_in
        # Approving opens the person's records to someone else.
        before_action :require_recent_second_factor, only: :approve

        after_action :add_csrf_token_header_to_response

        respond_to :json

        def index
          render json: {
            services: RepresentativeService.all.map { |service| service_json(service) },
            representatives: current_user.grants_as_person.active.map do |grant|
              grant_json(grant, name: grant.representative_name)
            end,
            people: current_user.grants_as_representative.current.map do |grant|
              grant_json(grant, name: grant.person_name)
            end,
          }
        end

        # A representative asks. The answer has the code to hand to the person.
        def create
          form = RepresentativeRequestForm.new(
            user: current_user,
            name: verified_name,
            service: RepresentativeService.find(params[:service]),
            scopes: scopes_param,
          )
          result = form.submit
          analytics.representative_grant_requested(**result)
          return render_error(result) if !result.success?

          render json: { **grant_json(form.grant), code: form.grant.code }, status: :created
        end

        # A person looks at what the code they were handed is for.
        def lookup
          form = RepresentativeCodeForm.new(
            user: current_user, name: verified_name, code: params[:code],
          )
          result = form.submit
          analytics.representative_grant_code_entered(**result)
          return render_error(result) if !result.success?

          render json: grant_json(form.grant, name: form.grant.representative_name)
        end

        # The person approves it, or the parts of it they want.
        def approve
          form = RepresentativeApprovalForm.new(
            user: current_user,
            name: verified_name,
            code: params[:code],
            scopes: scopes_param,
            days: params[:days],
          )
          result = form.submit
          analytics.representative_grant_approved(**result)
          return render_error(result) if !result.success?

          notify_of_representative(form.grant)
          render json: grant_json(form.grant, name: form.grant.representative_name)
        end

        # Either of the two ends it, or the representative takes back a request.
        def destroy
          grant = find_current_grant(params[:id])
          return render_not_found if grant.nil?

          end_grant(grant)
          head :no_content
        end

        private

        def scopes_param
          params.permit(scopes: [])[:scopes]
        end

        def service_json(service, scopes: service.scopes)
          {
            id: service.issuer,
            name: service.name,
            scopes: scopes.map { |scope| { id: scope, description: service.description(scope) } },
          }
        end

        def grant_json(grant, name: nil)
          {
            id: grant.uuid,
            service: service_json(grant.service, scopes: grant.scopes),
            name:,
            approved_at: grant.approved_at,
            expires_at: grant.expires_at,
            last_used_at: grant.last_used_at,
          }
        end

        def render_error(result)
          render json: { error: result.first_error_message }, status: :unprocessable_content
        end

        def require_sign_in
          return if user_fully_authenticated? && !session_total_duration_expired?
          render_unauthorized
        end

        def require_recent_second_factor
          render_unauthorized if !recently_authenticated_2fa?
        end

        def render_unauthorized
          render json: { error: 'Unauthorized' }, status: :unauthorized
        end
      end
    end
  end
end
