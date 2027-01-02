require 'rails_helper'

RSpec.describe PhoneConfiguration do
  describe 'Associations' do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to validate_presence_of(:encrypted_phone) }
  end

  let(:phone) { '+1 703 555 1212' }

  let(:phone_configuration) { create(:phone_configuration, phone: phone) }

  describe 'creation' do
    it 'stores an encrypted form of the phone number' do
      expect(phone_configuration.encrypted_phone).to_not be_blank
    end

    it 'stores a fingerprint of the phone number' do
      expect(phone_configuration.phone_fingerprint).to eq(
        Pii::Fingerprinter.fingerprint(Phonelib.parse(phone).e164),
      )
    end

    context 'with a blank phone number' do
      let(:phone_configuration) { build(:phone_configuration, phone: nil) }

      it 'does not set a fingerprint' do
        expect(phone_configuration.phone_fingerprint).to be_nil
      end
    end

    context 'when the phone was saved before fingerprints were stored' do
      it 'works out the fingerprint from the phone number' do
        phone_configuration.save!
        phone_configuration.update_columns(phone_fingerprint: nil)

        expect(PhoneConfiguration.find(phone_configuration.id).phone_fingerprint).to eq(
          Pii::Fingerprinter.fingerprint(Phonelib.parse(phone).e164),
        )
      end
    end

    context 'when the phone is later updated' do
      let(:new_phone) { '+1 703 555 9999' }

      it 'updates the fingerprint to match the new phone number' do
        phone_configuration.update!(phone: new_phone)

        expect(phone_configuration.phone_fingerprint).to eq(
          Pii::Fingerprinter.fingerprint(Phonelib.parse(new_phone).e164),
        )
      end
    end
  end

  describe 'encrypted attributes' do
    it 'decrypts phone' do
      expect(phone_configuration.phone).to eq phone
    end

    context 'with unnormalized phone' do
      let(:phone) { '  555 555 5555     ' }
      let(:normalized_phone) { '555 555 5555' }

      it 'normalizes phone' do
        expect(phone_configuration.phone).to eq normalized_phone
      end
    end
  end

  describe '#masked_phone' do
    let(:phone_configuration) { build(:phone_configuration, phone: phone) }
    let(:phone) { '+1 703 555 1212' }

    subject(:masked_phone) { phone_configuration.masked_phone }

    it 'masks the phone number, leaving the last 4 digits' do
      expect(masked_phone).to eq('(***) ***-1212')
    end

    context 'with a blank phone number' do
      let(:phone) { '   ' }

      it 'is the empty string' do
        expect(masked_phone).to eq('')
      end
    end

    context 'with an international number' do
      let(:phone) { '+212 636-023853' }

      it 'keeps the groupings and leaves the last 4 digits' do
        expect(masked_phone).to eq('** ** ** 38 53')
      end
    end
  end
end
