require 'rails_helper'

RSpec.describe DigitalId::ProofingData do
  subject(:data) { described_class.new(result, today: Date.new(2026, 12, 15)) }

  let(:doc_type) { 'org.iso.23220.photoid.1' }
  let(:elements) do
    {
      'org.iso.23220.1/family_name_unicode' => 'Eriksson',
      'org.iso.23220.1/given_name_unicode' => 'Anna Maria',
      'org.iso.23220.1/birth_date' => { 'birth_date' => '1974-08-12' },
      'org.iso.23220.1/document_number' => 'L898902C3',
      'org.iso.23220.1/issuing_country' => 'US',
      'org.iso.23220.1/expiry_date' => '2031-04-15',
    }
  end
  let(:result) do
    DigitalId::MdocVerifier::Result.new(success: true, doc_type:, elements:)
  end
  let(:names) do
    {
      'org.iso.23220.photoid.1' => {
        'family_name' => 'org.iso.23220.1/family_name_unicode',
        'given_name' => 'org.iso.23220.1/given_name_unicode',
        'birth_date' => 'org.iso.23220.1/birth_date',
        'document_number' => 'org.iso.23220.1/document_number',
        'issuing_country' => 'org.iso.23220.1/issuing_country',
        'expiry_date' => 'org.iso.23220.1/expiry_date',
      },
      'org.iso.18013.5.1.mDL' => {
        'family_name' => 'org.iso.18013.5.1/family_name',
        'given_name' => 'org.iso.18013.5.1/given_name',
        'birth_date' => 'org.iso.18013.5.1/birth_date',
        'document_number' => 'org.iso.18013.5.1/document_number',
        'jurisdiction' => 'org.iso.18013.5.1/issuing_jurisdiction',
        'state' => 'org.iso.18013.5.1/resident_state',
        'expiry_date' => 'org.iso.18013.5.1/expiry_date',
      },
    }
  end

  before do
    allow(IdentityConfig.store).to receive(:digital_id_elements).and_return(names)
  end

  it 'makes passport attributes without a machine readable zone from an ID made from a passport' do
    expect(data.error).to be_nil
    expect(data.pii.to_h).to include(
      first_name: 'Anna Maria',
      last_name: 'Eriksson',
      dob: '1974-08-12',
      document_number: 'L898902C3',
      issuing_country_code: 'US',
      passport_expiration: '2031-04-15',
      mrz: nil,
      document_type_received: 'passport',
    )
  end

  context 'with a mobile driver\'s license' do
    let(:doc_type) { 'org.iso.18013.5.1.mDL' }
    let(:elements) do
      {
        'org.iso.18013.5.1/family_name' => 'Eriksson',
        'org.iso.18013.5.1/given_name' => 'Anna',
        'org.iso.18013.5.1/birth_date' => '1974-08-12',
        'org.iso.18013.5.1/document_number' => 'D1234567',
        'org.iso.18013.5.1/issuing_jurisdiction' => 'US-UT',
        'org.iso.18013.5.1/resident_state' => 'UT',
        'org.iso.18013.5.1/expiry_date' => '2030-01-01T00:00:00Z',
      }
    end

    it 'makes state ID attributes' do
      expect(data.error).to be_nil
      expect(data.pii.to_h).to include(
        last_name: 'Eriksson',
        state: 'UT',
        state_id_jurisdiction: 'UT',
        state_id_number: 'D1234567',
        state_id_expiration: '2030-01-01',
        document_type_received: 'mobile_drivers_license',
      )
    end
  end

  context 'without a date of birth' do
    let(:elements) { super().except('org.iso.23220.1/birth_date') }

    it 'cannot be used' do
      expect(data.error).to eq(:elements_missing)
    end
  end

  context 'with someone under the minimum age' do
    before { allow(IdentityConfig.store).to receive(:idv_min_age_years).and_return(18) }

    it 'cannot be used until the birthday they reach it' do
      elements['org.iso.23220.1/birth_date'] = { 'birth_date' => '2008-12-16' }
      expect(described_class.new(result, today: Date.new(2026, 12, 15)).error).to eq(:minimum_age)
      expect(described_class.new(result, today: Date.new(2026, 12, 16)).error).to be_nil
    end
  end

  context 'when the document it was made from has expired' do
    let(:elements) { super().merge('org.iso.23220.1/expiry_date' => '2026-12-01') }

    it 'cannot be used' do
      expect(data.error).to eq(:document_expired)
    end
  end

  context 'with the names in the application defaults' do
    let(:names) do
      defaults = YAML.safe_load_file(Rails.root.join('config', 'application.yml.default'))
      JSON.parse(defaults['digital_id_elements'])
    end

    it 'reads Apple\'s photo ID, whose names end in _unicode' do
      expect(data.pii.to_h).to include(first_name: 'Anna Maria', last_name: 'Eriksson')
    end

    context 'with Google Wallet\'s ID pass as an ISO photo ID, whose names do not' do
      let(:elements) do
        {
          'org.iso.23220.1/family_name' => 'Eriksson',
          'org.iso.23220.1/given_name' => 'Anna Maria',
          'org.iso.23220.1/birth_date' => '1974-08-12',
          'org.iso.23220.1/document_number' => 'L898902C3',
          'org.iso.23220.1/issuing_country' => 'US',
          'org.iso.23220.1/expiry_date' => '2031-04-15',
        }
      end

      it 'makes the same passport attributes' do
        expect(data.error).to be_nil
        expect(data.pii.to_h).to include(
          first_name: 'Anna Maria', last_name: 'Eriksson', dob: '1974-08-12',
          document_number: 'L898902C3', document_type_received: 'passport', mrz: nil
        )
      end
    end

    context 'with Google Wallet\'s ID pass in its own document type' do
      let(:doc_type) { 'com.google.wallet.idcard.1' }
      let(:elements) do
        {
          'org.iso.18013.5.1/family_name' => 'Eriksson',
          'org.iso.18013.5.1/given_name' => 'Anna Maria',
          'org.iso.18013.5.1/birth_date' => '1974-08-12',
          'org.iso.18013.5.1/document_number' => 'L898902C3',
          'org.iso.18013.5.1/issuing_country' => 'US',
          'org.iso.18013.5.1/expiry_date' => '2031-04-15',
        }
      end

      it 'is a passport, not a state ID' do
        expect(data.passport_derived?).to eq(true)
        expect(data.error).to be_nil
        expect(data.pii.to_h).to include(
          first_name: 'Anna Maria', last_name: 'Eriksson', document_number: 'L898902C3',
          passport_expiration: '2031-04-15', document_type_received: 'passport'
        )
      end
    end
  end

  context 'with a document type that has no element names configured' do
    let(:doc_type) { 'com.example.unknown' }

    it 'cannot be used' do
      expect(data.error).to eq(:elements_missing)
    end
  end
end
