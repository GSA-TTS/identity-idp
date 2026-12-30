FactoryBot.define do
  factory :sts_resource do
    consent_image_uri { 'sp-logos/DOS.svg' }
    initiate_login_uri { 'https://mytravel.state.gov/s/' }
    issuer { "issuer-#{SecureRandom.hex(4)}" }
    learn_link { 'https://mytravel.state.gov/s/' }
    min_ial { Saml::Idp::Constants::IAL_AUTH_ONLY_ACR }
    uri { "https://example.com/api/#{SecureRandom.hex(4)}" }
    # rubocop:disable Layout/LineLength
    consent_text do
      {
        'en' => {
          'about' => ' Use MyTravelGov to apply for, renew, or track a U.S. passport online',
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
      # rubocop:enable Layout/LineLength
    end
  end
end
