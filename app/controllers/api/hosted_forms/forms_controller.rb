# frozen_string_literal: true

module Api
  module HostedForms
    # A published form, for anyone with its link: the questions, and what the form needs from the
    # person before they start.
    class FormsController < ApplicationController
      include HostedFormsConcern

      prepend_before_action :skip_session_load
      prepend_before_action :skip_session_expiration

      def show
        form = HostedForm.find_by(uuid: params[:id].to_s)
        agency = ::HostedForms::Agency.find(form.issuer) if form
        return render_error('not_found', :not_found) if !agency&.publishes?

        version = form.open_version
        return render_error('retired', :gone) if version.nil?

        render json: {
          **version.reference,
          definition: version.definition,
          agency: agency.name,
          acr_values: version.acr_values,
          prefill: version.prefill,
          sign_in_again: version.sign_in_again,
          retention_days: version.retention_days,
          max_bytes: IdentityConfig.store.hosted_forms_max_envelope_bytes,
        }
      end
    end
  end
end
