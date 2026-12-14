require 'rails_helper'

RSpec.describe Proofing::Socure::ApiSelector do
  let(:user_uuid) { SecureRandom.uuid }
  let(:product) { :kyc }
  let(:riskos_enabled) { true }
  let(:riskos_percent) { 100 }
  let(:docv_enabled) { false }
  let(:kyc_enabled) { true }
  let(:phone_risk_enabled) { false }

  before do
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_enabled: riskos_enabled,
      socure_riskos_percent: riskos_percent,
      socure_riskos_docv_enabled: docv_enabled,
      socure_riskos_kyc_enabled: kyc_enabled,
      socure_riskos_phone_risk_enabled: phone_risk_enabled,
    )
    reload_ab_tests
  end

  describe '.riskos?' do
    subject(:riskos?) { described_class.riskos?(product:, user_uuid:) }

    context 'when the main switch, the product switch and the A/B test all select RiskOS' do
      it { is_expected.to eq(true) }
    end

    context 'when the main switch is off' do
      let(:riskos_enabled) { false }

      it { is_expected.to eq(false) }
    end

    context 'when the product switch is off' do
      let(:kyc_enabled) { false }

      it { is_expected.to eq(false) }
    end

    context 'when the main switch is off but the product switch is on' do
      let(:riskos_enabled) { false }
      let(:kyc_enabled) { true }

      it { is_expected.to eq(false) }
    end

    context 'when the RiskOS percent is 0' do
      let(:riskos_percent) { 0 }

      it { is_expected.to eq(false) }
    end

    context 'when there is no user UUID' do
      let(:user_uuid) { nil }

      it { is_expected.to eq(false) }
    end

    context 'when the product is unknown' do
      let(:product) { :reason_codes }

      it 'raises an error' do
        expect { riskos? }.to raise_error(
          described_class::UnknownProductError,
          'Unknown Socure product: :reason_codes',
        )
      end
    end

    context 'with each product switch' do
      let(:docv_enabled) { true }
      let(:kyc_enabled) { false }
      let(:phone_risk_enabled) { true }

      it 'applies only the switch for the requested product' do
        expect(described_class.riskos?(product: :docv, user_uuid:)).to eq(true)
        expect(described_class.riskos?(product: :kyc, user_uuid:)).to eq(false)
        expect(described_class.riskos?(product: :phone_risk, user_uuid:)).to eq(true)
      end
    end

    context 'when the RiskOS percent is 50' do
      let(:riskos_percent) { 50 }
      let(:user_uuids) { Array.new(1_000) { SecureRandom.uuid } }

      it 'puts roughly half of users in the RiskOS group' do
        riskos_count = user_uuids.count do |uuid|
          described_class.riskos?(product:, user_uuid: uuid)
        end

        expect(riskos_count).to be_within(100).of(500)
      end

      it 'always gives a user the same answer' do
        answers = Array.new(5) { described_class.riskos?(product:, user_uuid:) }

        expect(answers.uniq.size).to eq(1)
      end

      it 'gives a user the same answer for every enabled product' do
        allow(IdentityConfig.store).to receive_messages(
          socure_riskos_docv_enabled: true,
          socure_riskos_phone_risk_enabled: true,
        )

        user_uuids.first(50).each do |uuid|
          answers = described_class::PRODUCTS.map do |each_product|
            described_class.riskos?(product: each_product, user_uuid: uuid)
          end
          expect(answers.uniq.size).to eq(1)
        end
      end
    end
  end

  describe '.api_for' do
    subject(:api_for) { described_class.api_for(product:, user_uuid:) }

    context 'when the user gets RiskOS' do
      it { is_expected.to eq(:riskos) }
    end

    context 'when the user gets legacy' do
      let(:riskos_enabled) { false }

      it { is_expected.to eq(:legacy) }
    end
  end
end
