require 'rails_helper'

RSpec.describe Risc::SecurityEventsController do
  include Rails.application.routes.url_helpers

  let(:user) { create(:user) }
  let(:identity) { IdentityLinker.new(user, service_provider).link_identity }
  let(:service_provider) { create(:service_provider) }

  let(:rp_private_key) do
    OpenSSL::PKey::RSA.new(
      File.read(Rails.root.join('keys', 'saml_test_sp.key')),
    )
  end

  describe '#create' do
    let(:action) { post :create, body: jwt, as: :secevent_jwt }
    let(:jti) { SecureRandom.urlsafe_base64 }
    let(:event_type) { SecurityEvent::AUTHORIZATION_FRAUD_DETECTED }
    let(:jwt_payload) do
      {
        iss: identity.service_provider,
        jti: jti,
        iat: Time.zone.now.to_i,
        aud: api_risc_security_events_url,
        events: {
          event_type => {
            subject: {
              subject_type: 'iss-sub',
              iss: root_url,
              sub: AgencyIdentityLinker.new(identity).link_identity.uuid,
            },
          },
        },
      }
    end

    let(:jwt) { JWT.encode(jwt_payload, rp_private_key, 'RS256', typ: 'secevent+jwt') }

    it 'creates a security event record' do
      expect { action }
        .to(change { SecurityEvent.count }.by(1))

      expect(response.body).to be_empty
      expect(response.code.to_i).to eq(202) # Accepted
    end

    context 'with an occurred_at that is not a number' do
      before { jwt_payload[:events][event_type][:occurred_at] = Time.zone.now.to_i.to_s }

      it 'renders a bad request' do
        expect { action }.not_to(change { SecurityEvent.count })

        expect(response).to have_http_status(:bad_request)
        expect(JSON.parse(response.body)['err']).to eq('setData')
      end
    end

    context 'with events that are not an object' do
      before { jwt_payload[:events] = [event_type] }

      it 'renders a bad request' do
        action

        expect(response).to have_http_status(:bad_request)
      end
    end

    it 'tracks an successful in analytics' do
      stub_analytics

      action

      expect(@analytics).to have_logged_event(
        'RISC: Security event received',
        client_id: service_provider.issuer,
        event_type: event_type,
        jti: jti,
        success: true,
        user_id: user.uuid,
      )
    end

    context 'with a bad request' do
      before { jwt_payload[:aud] = 'http://bad.example' }

      it 'renders an error response and does not create a security event record' do
        expect { action }
          .to_not(change { SecurityEvent.count })

        expect(response).to be_bad_request

        json = JSON.parse(response.body).with_indifferent_access

        expect(json[:err]).to eq(SecurityEventForm::ErrorCodes::JWT_AUD)
        expect(json[:description]).to include("expected #{api_risc_security_events_url}")
      end

      it 'tracks an error event in analytics' do
        stub_analytics

        action

        expect(@analytics).to have_logged_event(
          'RISC: Security event received',
          client_id: service_provider.issuer,
          event_type: event_type,
          error_code: SecurityEventForm::ErrorCodes::JWT_AUD,
          error_details: kind_of(Hash),
          jti: jti,
          success: false,
          user_id: user.uuid,
        )
      end
    end
  end
end
