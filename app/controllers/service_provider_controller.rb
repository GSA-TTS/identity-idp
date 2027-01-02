# frozen_string_literal: true

class ServiceProviderController < ApplicationController
  protect_from_forgery with: :null_session

  # Tells the portal which settings this environment uses for one app, so that it can tell a
  # partner whether a saved change is live.
  def show
    authorize do
      if !IdentityConfig.store.service_provider_live_settings_enabled
        head :not_found
        return
      end

      # An app that isn't here is a normal answer. A 404 means that the question can't be answered.
      service_provider = ServiceProvider.find_by(issuer: params[:issuer].to_s)
      render json: {
        service_provider: service_provider && LiveServiceProviderPresenter.new(service_provider),
      }
    end
  end

  def update
    authorize do
      if !FeatureManagement.use_dashboard_service_providers?
        render json: { status: 'Service providers updater has not been enabled.' }
        return
      end

      ServiceProviderUpdater.new.run(sp_params['service_provider'])

      render json: { status: 'If the feature is enabled, service providers have been updated.' }
    end
  end

  # Tells the portal which errors an app's sign-in requests had in the last few days
  def recent_errors
    authorize do
      if !RecentIntegrationErrors.enabled?
        head :not_found
        return
      end

      render json: {
        errors: RecentIntegrationErrors.new(params[:issuer].to_s).all,
        days: RecentIntegrationErrors.days,
        checked_at: Time.zone.now.utc.iso8601,
      }
    end
  end

  private

  def authorize
    if authorization_token_valid?
      yield
    else
      head :unauthorized
    end
  end

  def authorization_token_valid?
    return false if authorization_token.blank?
    ActiveSupport::SecurityUtils.secure_compare(
      authorization_token,
      IdentityConfig.store.dashboard_api_token,
    )
  end

  def authorization_token
    request.headers['X-LOGIN-DASHBOARD-TOKEN']
  end

  def sp_params
    if request.headers['Content-Type'] == 'gzip/json'
      body = request.body.read
      if body.present?
        JSON.parse(Zlib.gunzip(body))
      else
        {}
      end
    else
      params.permit(service_provider: {})
    end
  end
end
