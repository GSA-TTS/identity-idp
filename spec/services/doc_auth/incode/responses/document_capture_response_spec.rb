# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DocAuth::Incode::Responses::DocumentCaptureResponse do
  # 1990-06-15 12:00:00 UTC in epoch milliseconds (noon avoids TZ day-boundary drift)
  let(:birth_date_ms) { Time.utc(1990, 6, 15, 12).to_i * 1000 }

  let(:ocr_data) do
    {
      name: { firstName: 'Testy', middleName: 'T', paternalLastName: 'Testerson' },
      birthDate: birth_date_ms,
      addressFields: {
        street: '123 Main St',
        city: 'Anytown',
        state: 'VA',
        postalCode: '20001',
      },
      documentNumber: 'D1234567',
      issuingState: 'VA',
      issuedAt: '2020-01-01',
      expireAt: '2030-01-01',
      gender: 'M',
      typeOfId: 'DriversLicense',
    }
  end

  let(:score) { { idValidation: { overall: { status: 'OK', value: 100 } } } }

  subject(:response) { described_class.new(ocr_data:, score:) }

  describe 'pii_from_doc' do
    it 'maps the Incode OCR fields onto a Pii::StateId' do
      pii = response.pii_from_doc

      expect(pii).to be_a(Pii::StateId)
      expect(pii.first_name).to eq('Testy')
      expect(pii.middle_name).to eq('T')
      expect(pii.last_name).to eq('Testerson')
      expect(pii.address1).to eq('123 Main St')
      expect(pii.city).to eq('Anytown')
      expect(pii.state).to eq('VA')
      expect(pii.zipcode).to eq('20001')
      expect(pii.dob).to eq(Date.new(1990, 6, 15))
      expect(pii.sex).to eq('male')
      expect(pii.state_id_number).to eq('D1234567')
      expect(pii.state_id_jurisdiction).to eq('VA')
      expect(pii.state_id_issued).to eq(Date.new(2020, 1, 1))
      expect(pii.state_id_expiration).to eq(Date.new(2030, 1, 1))
      expect(pii.document_type_received).to eq(Idp::Constants::DocumentTypes::DRIVERS_LICENSE)
    end

    it 'falls back to a state ID card type for non-DL documents' do
      ocr_data[:typeOfId] = 'IdentificationCard'

      expect(response.pii_from_doc.document_type_received)
        .to eq(Idp::Constants::DocumentTypes::STATE_ID_CARD)
    end
  end

  describe '#success?' do
    context 'when idValidation.overall.status is OK' do
      it 'is a successful doc auth response' do
        expect(response.success?).to eq(true)
        expect(response.errors).to eq({})
      end
    end

    context 'when idValidation.overall.status is not OK' do
      let(:score) { { idValidation: { overall: { status: 'FAIL', value: 20 } } } }

      it 'is not successful and surfaces an id_validation error' do
        expect(response.success?).to eq(false)
        expect(response.errors).to eq(id_validation: { status: 'FAIL' })
      end
    end
  end

  describe '#extra_attributes' do
    it 'includes the vendor and id validation status' do
      expect(response.extra).to include(
        vendor: 'Incode',
        id_validation_status: 'OK',
        document_type_received: Idp::Constants::DocumentTypes::DRIVERS_LICENSE,
      )
    end
  end
end
