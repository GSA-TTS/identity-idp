require 'rails_helper'

RSpec.describe StsConsentPresenter do
  let(:friendly_name) { 'friendly name' }
  let(:sp) { create(:service_provider, friendly_name:) }
  let(:sts_resource) do
    build(
      :sts_resource,
      consent_image_uri: 'sp-logos/DOS.svg',
      learn_link: 'https://mytravel.state.gov/s/',
      consent_text: {
        'en' => {
          'about' => 'Use MyTravelGov to apply for, renew, or track a U.S. passport online',
          'permissions_description' => 'See and change your passport applications.',
          'service_permission' => 'Start and submit your passport renewal',
          'shared_info_description' => 'Full name, date of birth, mailing address',
        },
        'es' => {
          'about' => 'Use MyTravelGov para solicitar, a un pasaporte estadounidense en línea',
          'permissions_description' => 'Vea y modifique sus solicitudes de pasaporte.',
          'service_permission' => 'Inicie y envíe la renovación de su pasaporte',
          'shared_info_description' => 'Nombre completo, fecha de nacimiento, dirección postal',
        },
      },
    )
  end

  subject(:presenter) { described_class.new(resource: sts_resource, sp:) }

  describe '#image_uri' do
    it 'returns the resource image uri' do
      expect(presenter.image_uri).to eq('sp-logos/DOS.svg')
    end
  end

  describe '#learn_link' do
    it 'returns the resource learn link' do
      expect(presenter.learn_link).to eq('https://mytravel.state.gov/s/')
    end
  end

  describe '#name' do
    it 'returns the friendly name' do
      expect(presenter.name).to eq(friendly_name)
    end
  end

  describe '#about' do
    it 'returns the localized about text' do
      expect(presenter.about).to eq(
        'Use MyTravelGov to apply for, renew, or track a U.S. passport online',
      )
    end
  end

  describe '#permissions_description' do
    it 'returns the localized permissions description' do
      expect(presenter.permissions_description).to eq(
        'See and change your passport applications.',
      )
    end
  end

  describe '#service_permission' do
    it 'returns the localized service permission' do
      expect(presenter.service_permission).to eq('Start and submit your passport renewal')
    end
  end

  describe '#shared_info_description' do
    it 'returns the localized shared information description' do
      expect(presenter.shared_info_description).to eq(
        'Full name, date of birth, mailing address',
      )
    end
  end

  context 'when the locale is Spanish' do
    before do
      allow(I18n).to receive(:locale).and_return('es')
    end

    it 'returns the Spanish consent text' do
      expect(presenter.about).to eq(
        'Use MyTravelGov para solicitar, a un pasaporte estadounidense en línea',
      )
      expect(presenter.permissions_description).to eq(
        'Vea y modifique sus solicitudes de pasaporte.',
      )
      expect(presenter.service_permission).to eq(
        'Inicie y envíe la renovación de su pasaporte',
      )
      expect(presenter.shared_info_description).to eq(
        'Nombre completo, fecha de nacimiento, dirección postal',
      )
    end
  end
end
