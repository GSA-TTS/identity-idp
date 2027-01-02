require 'rails_helper'

RSpec.describe Idv::DocumentCaptureConcern, type: :controller do
  controller(ApplicationController) do
    include Idv::DocumentCaptureConcern

    attr_accessor :document_capture_session, :facial_match

    def resolved_authn_context_result
      Struct.new(:facial_match?).new(facial_match)
    end
  end

  let(:user) { create(:user) }
  let(:flag) { false }
  let(:digital_id) { { format: 'openid4vp_dc_api', doc_type: 'org.iso.23220.photoid.1' } }
  let(:document_capture_session) do
    DocumentCaptureSession.create!(user:, requested_at: Time.zone.now)
  end

  before do
    allow(IdentityConfig.store).to receive(:digital_id_satisfies_facial_match).and_return(flag)
    document_capture_session.request_wallet_id!
    document_capture_session.store_result_from_response(
      DocAuth::Response.new(
        success: true,
        pii_from_doc: Pii::Passport.new(
          **Pii::Passport.members.index_with { nil },
          first_name: 'Anna', last_name: 'Eriksson', dob: '1974-08-12',
          document_type_received: 'passport'
        ),
      ),
      attempt: 1,
      digital_id:,
    )
    controller.document_capture_session = document_capture_session
    controller.facial_match = true
  end

  it 'matches the requested document type only when the result came from a wallet' do
    expect(controller.send(:document_type_match?)).to eq(true)
  end

  it 'does not let a wallet ID stand in for the selfie by default' do
    expect(controller.selfie_requirement_met?).to eq(false)
  end

  context 'when the setting is on' do
    let(:flag) { true }

    it 'does not let an ID a wallet platform made from a passport stand in for the selfie' do
      expect(controller.selfie_requirement_met?).to eq(false)
    end

    context 'when Login.gov names the platform as an issuer it accepts' do
      let(:digital_id) do
        { format: 'openid4vp_dc_api', doc_type: 'org.iso.23220.photoid.1', issuer: '/CN=Platform' }
      end

      before do
        allow(IdentityConfig.store).to receive(:digital_id_platform_id_issuers)
          .and_return(['/CN=Platform'])
      end

      it 'lets the verified wallet ID stand in for the selfie' do
        expect(controller.selfie_requirement_met?).to eq(true)
      end
    end

    context 'for a state mobile driver license' do
      let(:digital_id) { { format: 'openid4vp_dc_api', doc_type: 'org.iso.18013.5.1.mDL' } }

      it 'lets the verified wallet ID stand in for the selfie' do
        expect(controller.selfie_requirement_met?).to eq(true)
      end
    end
  end

  context 'when no facial match is asked for' do
    before { controller.facial_match = false }

    it 'needs no selfie' do
      expect(controller.selfie_requirement_met?).to eq(true)
    end
  end

  context 'for a result that did not come from a wallet' do
    let(:flag) { true }
    let(:digital_id) { nil }

    it 'neither matches the requested type nor stands in for the selfie' do
      expect(controller.send(:document_type_match?)).to eq(false)
      expect(controller.selfie_requirement_met?).to eq(false)
    end
  end
end
