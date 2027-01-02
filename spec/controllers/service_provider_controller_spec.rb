require 'rails_helper'

RSpec.describe ServiceProviderController do
  include SamlAuthHelper

  describe '#show' do
    let(:service_provider) do
      create(
        :service_provider,
        issuer: 'urn:gov:gsa:openidconnect:sp:live_settings',
        friendly_name: 'Live Settings',
        redirect_uris: ['https://app.example.gov/result'],
        certs: ['saml_test_sp'],
        iaa: 'GSA-SECRET-1',
        iaa_end_date: Date.new(2030, 1, 1),
      )
    end
    let(:token) { '123ABC' }
    let(:enabled) { true }
    let(:json) { JSON.parse(response.body, symbolize_names: true) }

    before do
      request.headers['X-LOGIN-DASHBOARD-TOKEN'] = token
      allow(IdentityConfig.store).to receive(:service_provider_live_settings_enabled)
        .and_return(enabled)
    end

    it 'returns the settings that sign-in uses for the app' do
      get :show, params: { issuer: service_provider.issuer }

      expect(response).to have_http_status(:ok)
      expect(json[:service_provider]).to include(
        issuer: service_provider.issuer,
        friendly_name: 'Live Settings',
        redirect_uris: ['https://app.example.gov/result'],
        updated_at: service_provider.updated_at.iso8601,
      )
    end

    it 'sends certificates in full when they are stored as a file name' do
      get :show, params: { issuer: service_provider.issuer }

      expect(json[:service_provider][:certs]).to eq(service_provider.ssl_certs.map(&:to_pem))
      expect(json[:service_provider][:certs].first).to start_with('-----BEGIN CERTIFICATE-----')
    end

    it 'leaves out settings that only Login.gov staff manage' do
      get :show, params: { issuer: service_provider.issuer }

      expect(json[:service_provider].keys).to match_array(
        LiveServiceProviderPresenter::SETTINGS + %i[certs updated_at],
      )
      expect(response.body).to_not include('GSA-SECRET-1')
    end

    it 'says that it has no settings for an app it does not know' do
      get :show, params: { issuer: 'urn:gov:gsa:openidconnect:sp:unknown' }

      expect(response).to have_http_status(:ok)
      expect(json).to eq(service_provider: nil)
    end

    it 'says that it has no settings when no issuer is sent' do
      get :show

      expect(json).to eq(service_provider: nil)
    end

    context 'when the setting is off' do
      let(:enabled) { false }

      it 'returns a 404' do
        get :show, params: { issuer: service_provider.issuer }

        expect(response).to have_http_status(:not_found)
        expect(response.body).to be_blank
      end
    end

    [nil, '', 'BAD'].each do |bad_token|
      context "when the token is #{bad_token.inspect}" do
        let(:token) { bad_token }

        it 'returns a 401' do
          get :show, params: { issuer: service_provider.issuer }

          expect(response).to have_http_status(:unauthorized)
          expect(response.body).to be_blank
        end
      end
    end
  end

  describe '#update' do
    let(:dashboard_sp_issuer) { 'some-dashboard-service-provider' }
    let(:agency) { create(:agency) }
    let(:attributes) do
      {
        issuer: dashboard_sp_issuer,
        agency_id: agency.id,
        friendly_name: 'a friendly service provider',
        description: 'user friendly Login.gov dashboard',
        acs_url: 'http://sp.example.org/saml/login',
        assertion_consumer_logout_service_url: 'http://sp.example.org/saml/logout',
        block_encryption: 'aes256-cbc',
        certs: [saml_test_sp_cert],
        active: true,
      }
    end
    let(:dashboard_service_providers) { [attributes] }
    let(:token) { '123ABC' }
    let(:use_feature) { true }

    before do
      headers(token)
      allow(IdentityConfig.store).to receive(:use_dashboard_service_providers) { use_feature }
    end

    context 'feature on, correct token in headers' do
      context 'with no body' do
        before do
          allow_any_instance_of(ServiceProviderUpdater).to receive(:dashboard_service_providers)
            .and_return(dashboard_service_providers)
          post :update
        end

        after do
          ServiceProvider.find_by(issuer: dashboard_sp_issuer)&.destroy
        end

        it 'returns 200' do
          expect(response.status).to eq 200
        end

        it 'updates the matching ServiceProvider in the DB' do
          sp = ServiceProvider.find_by(issuer: dashboard_sp_issuer)

          expect(sp.metadata[:agency]).to eq dashboard_service_providers.first[:agency]
          expect(sp.ssl_certs.first).to be_a OpenSSL::X509::Certificate
          expect(sp.active?).to eq true
        end

        context 'with CSRF protection enabled' do
          before do
            ActionController::Base.allow_forgery_protection = true
          end

          after do
            ActionController::Base.allow_forgery_protection = false
          end

          it 'ignores invalid CSRF tokens' do
            expect(response.status).to eq(200)
          end
        end
      end

      context 'with a service provider passed in via a request body' do
        describe 'with the req Content-Type set to "gzip/json"' do
          let(:friendly_name) { 'A new friendly name' }
          let(:body) do
            Zlib.gzip({ service_provider: attributes.merge(friendly_name:) }.to_json)
          end

          before do
            # Rails controller tests will fail unless the Content-Type is registered
            # Not needed in production
            Mime::Type.register 'gzip/json', :gzip_json
            request.headers['Content-Type'] = 'gzip/json'
            post :update, body:
          end

          after do
            Mime::Type.unregister :gzip_json
          end

          it 'returns 200' do
            expect(response.status).to eq 200
          end

          it 'updates the matching ServiceProvider in the DB' do
            sp = ServiceProvider.find_by(issuer: dashboard_sp_issuer)

            expect(sp.agency).to eq agency
            expect(sp.friendly_name).to eq friendly_name
            expect(sp.active?).to eq true
          end
        end

        describe 'with a different Content-Type' do
          let(:friendly_name) { 'A new friendly name' }
          let(:params) { { service_provider: attributes.merge(friendly_name:) } }

          before do
            request.headers['Content-Type'] = 'application/json'
            post :update, params:
          end

          it 'returns 200' do
            expect(response.status).to eq 200
          end

          it 'updates the matching ServiceProvider in the DB' do
            sp = ServiceProvider.find_by(issuer: dashboard_sp_issuer)

            expect(sp.agency).to eq agency
            expect(sp.friendly_name).to eq friendly_name
            expect(sp.active?).to eq true
          end
        end
      end
    end

    context 'incorrect token in header' do
      let(:token) { 'BAD' }

      it 'returns a 401' do
        post :update

        expect(response.status).to eq 401
      end
    end

    context 'missing token in header' do
      let(:token) { nil }

      it 'returns a 401' do
        post :update

        expect(response.status).to eq 401
      end
    end

    context 'feature off' do
      let(:use_feature) { false }
      before { post :update }

      it 'returns 200' do
        expect(response.status).to eq 200
      end

      it 'returns the body' do
        body = { status: 'Service providers updater has not been enabled.' }.to_json
        expect(response.body).to eq body
      end
    end

    def headers(token)
      request.headers['X-LOGIN-DASHBOARD-TOKEN'] = token
    end
  end

  describe '#recent_errors' do
    let(:service_provider) { create(:service_provider) }
    let(:token) { '123ABC' }
    let(:enabled) { true }
    let(:json) { JSON.parse(response.body, symbolize_names: true) }

    before do
      request.headers['X-LOGIN-DASHBOARD-TOKEN'] = token
      allow(IdentityConfig.store).to receive(:recent_integration_errors_enabled).and_return(true)
      RecentIntegrationErrors.record(
        step: :oidc_request_authorization,
        issuer: service_provider.issuer,
        integration_exists: true,
        error_details: { redirect_uri: { redirect_uri_no_match: true } },
      )
      allow(IdentityConfig.store).to receive(:recent_integration_errors_enabled).and_return(enabled)
    end

    it 'returns the errors of the app' do
      freeze_time do
        get :recent_errors, params: { issuer: service_provider.issuer }

        expect(response).to have_http_status(:ok)
        expect(json).to include(days: 3, checked_at: Time.zone.now.utc.iso8601)
        expect(json[:errors]).to match(
          [hash_including(type: 'redirect_uri_no_match', parameter: 'redirect_uri', count: 1)],
        )
      end
    end

    it 'returns an empty list for an app with no errors' do
      get :recent_errors, params: { issuer: 'another-app' }

      expect(json).to include(errors: [])
    end

    context 'when the setting is off' do
      let(:enabled) { false }

      it 'returns a 404' do
        get :recent_errors, params: { issuer: service_provider.issuer }

        expect(response).to have_http_status(:not_found)
      end
    end

    [nil, 'BAD'].each do |bad_token|
      context "when the token is #{bad_token.inspect}" do
        let(:token) { bad_token }

        it 'returns a 401' do
          get :recent_errors, params: { issuer: service_provider.issuer }

          expect(response).to have_http_status(:unauthorized)
          expect(response.body).to be_blank
        end
      end
    end
  end
end
