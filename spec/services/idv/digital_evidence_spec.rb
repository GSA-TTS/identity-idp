require 'rails_helper'

# NIST SP 800-63A-4 section 4.2.6: the IAL2 verification pathway each kind of
# digital evidence verifies the applicant by.
RSpec.describe Idv::DigitalEvidence do
  let(:facial_match_flag) { true }
  let(:platform_issuers) { [] }
  let(:digital_evidence) { described_class::MDL_WALLET }
  let(:digital_id) { { doc_type: 'org.iso.18013.5.1.mDL', issuer: '/CN=State IACA' } }
  let(:selfie_status) { :not_processed }
  let(:expiration) { '2099-12-31' }
  let(:result) do
    DocumentCaptureSessionResult.new(id: 'x', success: true).tap do |result|
      result.digital_evidence = digital_evidence
      result.digital_id = digital_id
      result.selfie_status = selfie_status
      result.pii = Pii::StateId.new(
        **Idp::Constants::MOCK_IDV_APPLICANT, state_id_expiration: expiration,
      )
    end
  end

  before do
    allow(IdentityConfig.store).to receive_messages(
      idv_digital_evidence_enabled: true,
      digital_id_satisfies_facial_match: facial_match_flag,
      digital_id_platform_id_issuers: platform_issuers,
    )
  end

  describe '.wallet_type' do
    it 'tells a state mDL from an ID a wallet platform made' do
      expect(described_class.wallet_type('org.iso.18013.5.1.mDL')).to eq('mdl_wallet')
      expect(described_class.wallet_type('org.iso.23220.photoid.1')).to eq('platform_wallet_id')
      expect(described_class.wallet_type('com.google.wallet.idcard.1')).to eq('platform_wallet_id')
    end
  end

  describe '.pathway_for' do
    subject(:pathway) { described_class.pathway_for(result) }

    it 'takes a state mDL by the digital evidence pathway (4.2.6.2)' do
      expect(pathway).to eq(['digital_evidence', nil])
    end

    context 'while the digital evidence pathway is not accepted' do
      let(:facial_match_flag) { false }

      it 'gives no pathway, so the existing level model applies' do
        expect(pathway).to eq([nil, nil])
      end
    end

    context 'for an mDL that names no expiry' do
      let(:expiration) { nil }

      it 'refuses it' do
        expect(pathway).to eq([nil, 'expiry_missing'])
      end
    end

    context 'for an ID a wallet platform made from a passport' do
      let(:digital_evidence) { described_class::PLATFORM_WALLET_ID }
      let(:digital_id) { { doc_type: 'org.iso.23220.photoid.1', issuer: '/CN=Platform' } }

      it 'refuses it while its issuer is not named' do
        expect(pathway).to eq([nil, 'issuer_not_accepted'])
      end

      context 'when Login.gov names its issuer' do
        let(:platform_issuers) { ['/CN=Platform'] }

        it 'takes it by the digital evidence pathway' do
          expect(pathway).to eq(['digital_evidence', nil])
        end
      end
    end

    context 'for a passport chip read' do
      let(:digital_evidence) { described_class::PASSPORT_CHIP }
      let(:digital_id) { nil }

      it 'needs a selfie (4.2.6.3), whatever the wallet setting' do
        expect(pathway).to eq([nil, 'selfie_required'])
      end

      context 'with a selfie that matched the chip photo' do
        let(:selfie_status) { :success }

        it 'takes it by the biometric pathway' do
          expect(pathway).to eq(['biometric', nil])
        end
      end

      context 'with a selfie that did not match' do
        let(:selfie_status) { :fail }

        it 'still needs one' do
          expect(pathway).to eq([nil, 'selfie_required'])
        end
      end
    end

    context 'with the digital evidence path off' do
      before do
        allow(IdentityConfig.store).to receive(:idv_digital_evidence_enabled).and_return(false)
      end

      it 'takes nothing' do
        expect(pathway).to eq([nil, 'evidence_missing'])
      end
    end
  end
end
