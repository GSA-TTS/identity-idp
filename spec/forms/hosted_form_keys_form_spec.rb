require 'rails_helper'

RSpec.describe HostedFormKeysForm do
  let(:service_provider) { create(:service_provider, :active) }
  let(:agency) { HostedForms::Agency.new(service_provider) }
  let(:current) { key }
  let(:spare) { key }

  subject(:result) { described_class.new(agency:, current:, spare:).submit }

  def key
    %w[seal sign].index_with { public_jwk_for(new_sealing_key).stringify_keys }
  end

  it 'replaces the agency’s keys and no one else’s' do
    other = create(:hosted_form_key, issuer: 'urn:gov:example:other')
    create(:hosted_form_key, issuer: agency.issuer)

    expect(result.to_h).to eq(success: true, issuer: agency.issuer, key_count: 2)
    expect(agency.keys).to eq(
      [
        {
          'kid' => SealedEnvelope.thumbprint(current['seal']), 'role' => 'current', **current
        },
        { 'kid' => SealedEnvelope.thumbprint(spare['seal']), 'role' => 'spare', **spare },
      ],
    )
    expect(HostedFormKey.find(other.id)).to eq(other)
  end

  context 'without a spare' do
    let(:spare) { nil }

    it 'takes the spare that was there away' do
      create(:hosted_form_key, issuer: agency.issuer, role: 'spare')

      expect(result.success?).to eq(true)
      expect(agency.keys.pluck('role')).to eq(['current'])
    end
  end

  context 'without a current key' do
    let(:current) { {} }

    it 'changes nothing' do
      create(:hosted_form_key, issuer: agency.issuer)

      expect(result.errors).to include(:current)
      expect(agency.keys.size).to eq(1)
    end
  end

  context 'with a private half' do
    let(:current) { key.merge('sign' => key['sign'].merge('d' => 'private')) }

    it 'says so and keeps nothing' do
      expect(result.to_h[:error_details]).to eq(keys: { private_key: true })
      expect(agency.keys).to eq([])
    end
  end

  context 'with something that is not a P-256 key' do
    let(:current) { key.merge('sign' => { 'kty' => 'RSA' }) }
    let(:spare) { { 'seal' => key['seal'] } }

    it 'says which one' do
      expect(result.to_h[:error_details]).to eq(
        current: { invalid: true }, spare: { invalid: true },
      )
    end
  end

  context 'with the same key twice' do
    let(:spare) { { 'seal' => current['sign'], 'sign' => key['sign'] } }

    it 'is refused' do
      expect(result.to_h[:error_details]).to eq(keys: { repeated: true })
    end
  end
end
