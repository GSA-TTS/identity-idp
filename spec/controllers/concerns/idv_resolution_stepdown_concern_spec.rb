require 'rails_helper'

RSpec.describe IdvResolutionStepdownConcern do
  controller ApplicationController do
    include IdvResolutionStepdownConcern
  end

  let(:user) { create(:user) }
  before do
    stub_sign_in(user)
    allow(controller).to receive(:resolved_authn_context_result)
      .and_return(authn_context_result)
    allow(controller).to receive(:current_sp).and_return(service_provider)
  end

  let(:service_provider) { build(:service_provider) }
  let(:issuer) { service_provider.issuer }
  let(:authn_context_result) do
    instance_double(
      Component::Parser::Result,
      idv_resolution_stepdown_eligible?: idv_resolution_stepdown_eligible,
    )
  end
  let(:encrypted_pii) do
    SessionEncryptor.new.kms_encrypt({ first_name: 'Jane' }.to_json)
  end

  describe '#request_has_stepped_down?' do
    subject(:request_has_stepped_down) { controller.request_has_stepped_down? }
    before do
      controller.user_session[:idv_resolution_stepdown] = {
        issuer:,
        encrypted_pii:,
      }
    end

    context 'when request is stepdown eligible' do
      let(:idv_resolution_stepdown_eligible) { true }
      context 'with stored data for the current service provider' do
        it 'returns true' do
          expect(request_has_stepped_down).to be true
        end
      end

      context 'with stored data for another service provider' do
        let(:issuer) { 'other-issuer' }

        it 'returns false' do
          expect(request_has_stepped_down).to be false
        end
      end

      context 'without stored data' do
        before do
          controller.user_session[:idv_resolution_stepdown] = nil
        end
        it 'returns false' do
          expect(request_has_stepped_down).to be false
        end
      end
    end

    context 'without resolver eligibility' do
      let(:idv_resolution_stepdown_eligible) { false }

      before do
        controller.user_session[:idv_resolution_stepdown] = {
          issuer:,
          encrypted_pii:,
        }
      end

      it 'returns false' do
        expect(controller.request_has_stepped_down?).to be false
      end
    end
  end

  describe '#idv_resolution_stepdown_pii' do
    subject(:idv_resolution_stepdown_pii) { controller.idv_resolution_stepdown_pii }
    let(:idv_resolution_stepdown_eligible) { true }

    context 'with stored data' do
      before do
        controller.user_session[:idv_resolution_stepdown] = {
          issuer:,
          encrypted_pii:,
        }
      end

      it 'returns decrypted PII' do
        expect(idv_resolution_stepdown_pii.first_name).to eq('Jane')
      end

      context 'with another issuer' do
        before do
          controller.user_session[:idv_resolution_stepdown] = {
            issuer: 'urn:gov:gsa:openidconnect:other',
            encrypted_pii:,
          }
        end

        it 'returns false' do
          expect(idv_resolution_stepdown_pii).to be nil
        end
      end

      context 'without encrypted PII' do
        before do
          controller.user_session[:idv_resolution_stepdown] = {
            issuer:,
            encrypted_pii: nil,
          }
        end

        it 'returns false' do
          expect(idv_resolution_stepdown_pii).to be nil
        end
      end
    end
  end

  describe '#idv_resolution_stepdown_time' do
    subject(:idv_resolution_stepdown_time) { controller.idv_resolution_stepdown_time }
    let(:idv_resolution_stepdown_eligible) { true }
    let(:stepped_down_at) { Time.zone.parse('2026-11-25T14:30:00Z') }

    before do
      controller.user_session[:idv_resolution_stepdown] = {
        issuer:,
        encrypted_pii:,
        stepped_down_at: stepped_down_at&.iso8601,
      }
    end

    context 'when the person stepped down for the current service provider' do
      it 'returns the time of the step-down' do
        expect(idv_resolution_stepdown_time).to eq(stepped_down_at)
      end
    end

    context 'when the person stepped down for another service provider' do
      let(:issuer) { 'urn:gov:gsa:openidconnect:other' }

      it 'returns nil' do
        expect(idv_resolution_stepdown_time).to be_nil
      end
    end

    context 'when the stored step-down has no time' do
      let(:stepped_down_at) { nil }

      it 'returns nil' do
        expect(idv_resolution_stepdown_time).to be_nil
      end
    end
  end

  describe '#handle_identity_resolution_stepdown' do
    subject(:handle_identity_resolution_stepdown) { controller.handle_identity_resolution_stepdown }

    let(:idv_resolution_stepdown_eligible) { true }
    let(:redirect_url) { 'https://example.com/authorize' }
    let(:idv_session) do
      instance_double(
        Idv::Session,
        clear: nil,
        document_capture_session_uuid: 'document-capture-session-uuid',
      )
    end

    before do
      allow(controller).to receive(:idv_session).and_return(idv_session)
      allow(controller).to receive(:sp_session_request_url_with_updated_params)
        .and_return(redirect_url)
      allow(controller).to receive(:pii_to_be_stored).and_return({ first_name: 'Jane' })
      allow(controller).to receive(:redirect_to)
    end

    it 'stores stepdown data' do
      handle_identity_resolution_stepdown

      stepdown = controller.user_session[:idv_resolution_stepdown]
      decrypted_pii = JSON.parse(
        SessionEncryptor.new.kms_decrypt(stepdown[:encrypted_pii]),
        symbolize_names: true,
      )

      expect(stepdown).to include(
        issuer:,
        document_capture_session_uuid: 'document-capture-session-uuid',
      )
      expect(decrypted_pii).to eq(first_name: 'Jane')
    end

    context 'with stored stepdown data for the current service provider' do
      let(:stepped_down_at) { 1.hour.ago.iso8601 }

      before do
        controller.user_session[:idv_resolution_stepdown] = {
          issuer:,
          encrypted_pii:,
          stepped_down_at:,
          document_capture_session_uuid: 'existing-document-capture-session-uuid',
        }
      end

      it 'does not overwrite stepdown data' do
        expect(controller).not_to receive(:pii_to_be_stored)

        handle_identity_resolution_stepdown

        expect(controller.user_session[:idv_resolution_stepdown]).to include(
          issuer:,
          encrypted_pii:,
          stepped_down_at:,
          document_capture_session_uuid: 'existing-document-capture-session-uuid',
        )
      end
    end

    it 'clears the idv session' do
      handle_identity_resolution_stepdown

      expect(idv_session).to have_received(:clear)
    end

    it 'redirects to the service provider request' do
      handle_identity_resolution_stepdown

      expect(controller).to have_received(:redirect_to).with(redirect_url, allow_other_host: true)
    end
  end
end
