require 'rails_helper'

RSpec.describe Proofing::Socure::ApiSelector do
  let(:user_uuid) { SecureRandom.uuid }
  let(:riskos_enabled) { true }
  let(:docv_percent) { 0 }
  let(:kyc_percent) { 100 }
  let(:phone_risk_percent) { 0 }

  before do
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_enabled: riskos_enabled,
      socure_riskos_docv_percent: docv_percent,
      socure_riskos_kyc_percent: kyc_percent,
      socure_riskos_phone_risk_percent: phone_risk_percent,
    )
    reload_ab_tests
  end

  describe '.riskos?' do
    subject(:riskos?) { described_class.riskos?(product: :kyc, user_uuid:) }

    it 'returns true when RiskOS is enabled and the user is in the product percentage' do
      expect(riskos?).to eq(true)
    end

    it 'applies only the percentage for the requested product' do
      expect(described_class.riskos?(product: :docv, user_uuid:)).to eq(false)
      expect(described_class.riskos?(product: :phone_risk, user_uuid:)).to eq(false)
    end

    context 'when RiskOS is disabled' do
      let(:riskos_enabled) { false }

      it { is_expected.to eq(false) }
    end

    context 'when the product percentage is 0' do
      let(:kyc_percent) { 0 }

      it { is_expected.to eq(false) }
    end

    context 'when there is no user UUID' do
      let(:user_uuid) { nil }

      it { is_expected.to eq(false) }
    end

    it 'raises an error for an unknown product' do
      expect { described_class.riskos?(product: :reason_codes, user_uuid:) }.to raise_error(
        described_class::UnknownProductError,
        'Unknown Socure product: :reason_codes',
      )
    end

    context 'when products are at different percentages' do
      let(:docv_percent) { 5 }
      let(:kyc_percent) { 30 }
      let(:phone_risk_percent) { 100 }
      let(:user_uuids) { Array.new(1_000) { SecureRandom.uuid } }

      def riskos_users(product)
        user_uuids.select { |uuid| described_class.riskos?(product:, user_uuid: uuid) }
      end

      it 'starts one product small while another is at 100 percent' do
        expect(riskos_users(:phone_risk)).to eq(user_uuids)
        expect(riskos_users(:kyc).size).to be_within(80).of(300)
        expect(riskos_users(:docv).size).to be_within(40).of(50)
      end

      it 'moves the same users first for every product' do
        expect(riskos_users(:kyc)).to include(*riskos_users(:docv))
      end

      it 'always gives a user the same answer' do
        expect(riskos_users(:kyc)).to eq(riskos_users(:kyc))
      end
    end
  end
end
