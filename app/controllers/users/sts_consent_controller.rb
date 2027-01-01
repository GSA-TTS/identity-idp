# frozen_string_literal: true

module Users
  class StsConsentController < ApplicationController
    include SecureHeadersConcern

    before_action :ensure_sp_in_session_with_request_url, only: [:new, :create, :cancel]
    before_action :confirm_two_factor_authenticated
    before_action :confirm_token_exchange_enabled
    before_action :apply_secure_headers_override, only: [:new]

    def new
      analytics.sts_consent_visited(actor_issuer:, target_issuer:)
      @sts_consent_form = build_form
      @sts_presenter = StsConsentPresenter.new(resource: target_resource, sp: target_sp)
    end

    def create
      @sts_consent_form = build_form
      @sts_presenter = StsConsentPresenter.new(resource: target_resource, sp: target_sp)

      result = @sts_consent_form.submit(permitted_params)

      analytics.sts_consent_submitted(actor_issuer:, target_issuer:, **result)

      if result.success?
        notify_user_of_sts_consent
        redirect_to sp_session_request_url_with_updated_params, allow_other_host: true
      else
        render :new
      end
    end

    def cancel
      redirect_url = sp_return_url_resolver.return_to_sp_url

      analytics.sts_consent_cancelled(redirect_url:, actor_issuer:, target_issuer:)

      redirect_to redirect_url, allow_other_host: true
    end

    private

    def notify_user_of_sts_consent
      _event, disavowal_token = create_user_event_with_disavowal(:sp_user_consent_granted)
      target_friendly_name = target_service_provider&.friendly_name.presence || target_issuer
      actor_friendly_name = actor_service_provider&.friendly_name.presence || actor_issuer

      current_user.confirmed_email_addresses.each do |email_address_record|
        UserMailer.with(user: current_user, email_address: email_address_record)
          .sts_consent_granted(actor_friendly_name:, target_friendly_name:, disavowal_token:)
          .deliver_now_or_later
      end
    end

    def target_service_provider
      @target_service_provider ||= ServiceProvider.find_by(issuer: target_issuer)
    end

    def actor_service_provider
      @actor_service_provider ||= ServiceProvider.find_by(issuer: actor_issuer)
    end

    def build_form
      StsConsentForm.new(user: current_user, target_issuer:, actor_issuer:)
    end

    def target_resource
      StsResource.find_by(uri: resource)
    end

    def target_issuer
      sp_session[:sts_target_issuer]
    end

    def target_sp
      @target_sp ||= ServiceProvider.find_by(issuer: target_issuer)
    end

    def resource
      sp_session[:sts_resource]
    end

    # Like Redirect::ReturnToSpController, answer the actor's authorization request with
    # `access_denied` at its redirect URI (RFC 6749 section 4.1.2.1) when the request names one.
    def sp_return_url_resolver
      sp_request_params = UriService.params(sp_session[:request_url])

      SpReturnUrlResolver.new(
        service_provider: current_sp,
        oidc_state: sp_request_params[:state],
        oidc_redirect_uri: sp_request_params[:redirect_uri],
      )
    end

    def actor_issuer
      sp_session[:sts_actor_issuer]
    end

    def permitted_params
      params.require(:sts_consent_form).permit(:consent_given)
    end

    def confirm_token_exchange_enabled
      return if IdentityConfig.store.token_exchange_enabled

      redirect_to account_url
    end

    def ensure_sp_in_session_with_request_url
      return if sp_session&.dig(:request_url) &&
                target_issuer.present? &&
                actor_issuer.present? &&
                target_resource.present?

      redirect_to account_url
    end
  end
end
