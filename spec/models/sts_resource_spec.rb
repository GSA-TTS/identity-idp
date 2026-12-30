require 'rails_helper'

RSpec.describe StsResource do
  let(:service_provider) { create(:service_provider) }
  let(:issuer) { service_provider&.issuer }
  let(:uri) { 'https://www.example/api/action' }
  let(:consent_image_uri) { 'logo.svg' }
  let(:learn_link) { 'https://www.example/learn/more' }
  let(:initiate_login_uri) { 'https://www.example/initiate-login' }
  let(:en) do
    {
      'about' => ' Use MyTravelGov to apply for, renew, or track a U.S. passport online',
      'permissions_description' => 'See and change your passport applications.',
      'service_permission' => 'Start and submit your passport renewal',
      'shared_info_description' =>
        'Full name, date of birth, Social Security number, mailing address',
    }
  end
  # rubocop:disable Layout/LineLength
  let(:es) do
    {
      'about' => 'Use MyTravelGov para solicitar, renovar o dar seguimiento a un pasaporte estadounidense en línea',
      'permissions_description' => 'Vea y modifique sus solicitudes de pasaporte.',
      'service_permission' => 'Inicie y envíe la renovación de su pasaporte',
      'shared_info_description' => 'Nombre completo, fecha de nacimiento, número de Seguro Social, dirección postal',
    }
  end
  let(:consent_text) do
    {
      'en' => en,
      'es' => es,
      'fr' => {
        'about' => 'Utilisez MyTravelGov pour demander, renouveler ou suivre un passeport américain en ligne',
        'permissions_description' => 'Consultez et modifiez vos demandes de passeport.',
        'service_permission' => 'Commencez et soumettez le renouvellement de votre passeport',
        'shared_info_description' => 'Nom complet, date de naissance, numéro de sécurité sociale, adresse postale',
      },
      # rubocop:enable Layout/LineLength
      'zh' => {
        'about' => '使用 MyTravelGov 在线申请、续办或跟踪美国护照',
        'permissions_description' => '查看和更改您的护照申请。',
        'service_permission' => '开始并提交您的护照续办申请',
        'shared_info_description' => '全名、出生日期、社会安全号码、邮寄地址',
      },
    }
  end

  let(:min_ial) { nil }
  subject do
    build(
      :sts_resource, consent_image_uri:, consent_text:, initiate_login_uri:, issuer:,
                     learn_link:, min_ial:, uri:
    )
  end

  describe 'associations' do
    it 'belongs to a service provider' do
      expect(subject.issuer).to eq(service_provider.issuer)
    end
  end

  describe '#consent_text' do
    it 'stores consent text grouped by locale and field' do
      expect(subject.consent_text).to eq(consent_text)
    end
  end

  describe 'validations' do
    describe 'when it is valid' do
      it 'is valid' do
        expect(subject).to be_valid
      end
    end

    context 'when there is no service provider' do
      let(:service_provider) { nil }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:service_provider]).to eq ['Please fill in this field.']
      end
    end

    context 'when there is no uri' do
      let(:uri) { nil }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:uri]).to eq ['Please fill in this field.']
      end
    end

    context 'when uri is already taken' do
      let!(:sts_resource1) { create(:sts_resource, issuer:, uri:) }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:uri]).to eq ['has already been taken']
      end
    end

    context 'when min_ial is not one of the allowed values' do
      let(:min_ial) { Saml::Idp::Constants::IAL1_AUTHN_CONTEXT_CLASSREF }
      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:min_ial]).to eq ['is not included in the list']
      end
    end

    context 'when the min_ial is higher than the service provider IAL' do
      let(:min_ial) { Saml::Idp::Constants::IAL_VERIFIED_FACIAL_MATCH_REQUIRED_ACR }
      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:min_ial]).to be_present
      end
    end

    context 'it is missing consent text' do
      let(:es) do
        {
          'permissions_description' => 'Vea y modifique sus solicitudes de pasaporte.',
          'service_permission' => 'Inicie y envíe la renovación de su pasaporte',
        }
      end
      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:consent_text]).to eq(
          ['es is missing: about, shared_info_description'],
        )
      end
    end

    context 'when it is missing a consent_image_uri' do
      let(:consent_image_uri) { nil }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:consent_image_uri]).to eq ['Please fill in this field.']
      end
    end

    context 'when it is missing a learn_link' do
      let(:learn_link) { nil }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:learn_link]).to eq ['Please fill in this field.']
      end
    end

    context 'when learn_link is not a URI' do
      let(:learn_link) { 'not-a-link' }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:learn_link]).to eq ['is invalid']
      end
    end

    context 'when it is missing an initiate_login_uri' do
      let(:initiate_login_uri) { nil }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:initiate_login_uri]).to eq ['Please fill in this field.']
      end
    end

    context 'when initiate_login_uri is not a URI' do
      let(:initiate_login_uri) { 'not-a-link' }

      it 'is not valid' do
        expect(subject).not_to be_valid
        expect(subject.errors[:initiate_login_uri]).to eq ['is invalid']
      end
    end
  end
end
