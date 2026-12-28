require 'rails_helper'
require 'rake'

RSpec.describe 'sts_resources rake tasks' do
  before do
    Rake.application.rake_require 'tasks/sts_resources'
    Rake::Task.define_task(:environment)
    Rake::Task[task].reenable
  end

  let(:task) { 'sts_resources:upsert' }
  let(:service_provider) { create(:service_provider) }
  let(:issuer) { service_provider.issuer }
  let(:resource_uri) { 'http://localhost:9293/api/receive-token' }
  let(:consent_text) do
    {
      'en' => {
        'about' => 'Use MyTravelGov to apply for, renew, or track a U.S. passport online',
        'permissions_description' => 'See and change your passport applications.',
        'service_permission' => 'Start and submit your passport renewal',
        'shared_info_description' => 'Full name, date of birth, Social Security number, mailing address',
      },
      'es' => {
        'about' => 'Use MyTravelGov para solicitar, renovar o dar seguimiento a un pasaporte estadounidense en línea',
        'permissions_description' => 'Vea y modifique sus solicitudes de pasaporte.',
        'service_permission' => 'Inicie y envíe la renovación de su pasaporte',
        'shared_info_description' => 'Nombre completo, fecha de nacimiento, número de Seguro Social, dirección postal',
      },
      'fr' => {
        'about' => 'Utilisez MyTravelGov pour demander, renouveler ou suivre un passeport américain en ligne',
        'permissions_description' => 'Consultez et modifiez vos demandes de passeport.',
        'service_permission' => 'Commencez et soumettez le renouvellement de votre passeport',
        'shared_info_description' => 'Nom complet, date de naissance, numéro de sécurité sociale, adresse postale',
      },
      'zh' => {
        'about' => '使用 MyTravelGov 在线申请、续办或跟踪美国护照',
        'permissions_description' => '查看和更改您的护照申请。',
        'service_permission' => '开始并提交您的护照续办申请',
        'shared_info_description' => '全名、出生日期、社会安全号码、邮寄地址',
      },
    }
  end
  let(:yaml) do
    {
      'state_passport' => {
        'issuer' => issuer,
        'uri' => resource_uri,
        'consent_image_uri' => 'sp-logos/DOS.svg',
        'consent_text' => consent_text,
        'initiate_login_uri' => 'https://mytravel.state.gov/s/',
        'learn_link' => 'https://mytravel.state.gov/s/',
        'min_ial' => Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
      },
    }
  end

  before do
    allow(YAML).to receive(:load_file)
      .with(Rails.root.join('config/sts_resources.yml'))
      .and_return(yaml)
  end

  it 'creates an STS resource from the YAML file' do
    expect { Rake::Task[task].invoke }.to change(StsResource, :count).by(1)

    resource = StsResource.find_by!(uri: resource_uri)
    expect(resource).to have_attributes(
      consent_image_uri: 'sp-logos/DOS.svg',
      consent_text: consent_text,
      initiate_login_uri: 'https://mytravel.state.gov/s/',
      issuer: issuer,
      learn_link: 'https://mytravel.state.gov/s/',
      min_ial: Saml::Idp::Constants::IAL_AUTH_ONLY_ACR,
    )
  end

  it 'updates an existing STS resource from the YAML file' do
    create(
      :sts_resource,
      issuer:,
      uri: resource_uri,
      consent_image_uri: 'old-logo.svg',
    )

    expect { Rake::Task[task].invoke }.not_to change(StsResource, :count)
    expect(StsResource.find_by!(uri: resource_uri).consent_image_uri).to eq('sp-logos/DOS.svg')
  end

  context 'when the service provider is missing' do
    let(:issuer) { 'missing-issuer' }

    it 'exits with an error' do
      expect { Rake::Task[task].invoke }.to raise_error(SystemExit)
    end
  end
end
