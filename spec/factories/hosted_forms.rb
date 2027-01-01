FactoryBot.define do
  factory :hosted_form do
    uuid { SecureRandom.uuid }
    issuer { create(:service_provider, :active, :idv).issuer }

    trait :retired do
      retired_at { Time.zone.now }
    end
  end

  factory :hosted_form_version do
    hosted_form
    number { 1 }
    name { 'Weekly claim' }
    definition do
      {
        '$schema': HostedFormPublishForm::SCHEMA,
        name:,
        fields: [
          { name: 'name', type: 'fact', fact: 'FullName' },
          { name: 'worked', type: 'yesno', ask: 'Did you work this week?' },
        ],
      }.to_json
    end
    acr_values { Saml::Idp::Constants::IAL_VERIFIED_ACR }
    prefill { %w[given_name family_name] }
    retention_days { 30 }
    sign_in_again { false }
  end

  factory :hosted_form_key do
    transient do
      sealing_key { OpenSSL::PKey::EC.generate('prime256v1') }
      signing_key { OpenSSL::PKey::EC.generate('prime256v1') }
    end

    issuer { 'urn:gov:example:forms' }
    role { 'current' }
    sealing_jwk { SealedEnvelope.public_jwk(JWT::JWK.new(sealing_key).export) }
    signing_jwk { SealedEnvelope.public_jwk(JWT::JWK.new(signing_key).export) }
  end

  factory :hosted_form_submission do
    hosted_form_version
    user
    uuid { SecureRandom.uuid }
    issuer { hosted_form_version.hosted_form.issuer }
    subject { SecureRandom.uuid }
    status { HostedFormSubmission::STARTED }
    agency_keys { [build(:hosted_form_key, issuer:).published] }
    expires_at { 1.day.from_now }

    trait :submitted do
      status { HostedFormSubmission::SUBMITTED }
      device_jwk { build(:hosted_form_key).signing_jwk }
      envelopes { { agency_keys.first['kid'] => { 'ct' => 'sealed' } } }
      identity_envelopes { { agency_keys.first['kid'] => { 'ct' => 'sealed' } } }
      statement { 'statement' }
      byte_size { 100 }
      submitted_at { Time.zone.now }
      expires_at { 30.days.from_now }
    end

    trait :acknowledged do
      submitted
      status { HostedFormSubmission::ACKNOWLEDGED }
      envelopes { nil }
      identity_envelopes { nil }
      picked_up_at { Time.zone.now }
      acknowledged_at { Time.zone.now }
    end
  end

  factory :hosted_form_message do
    submission { association :hosted_form_submission, :submitted }
    uuid { SecureRandom.uuid }
    sender { HostedFormMessage::AGENCY }
    signed_by { 'key' }
    envelopes { { 'device' => { 'ct' => 'sealed' } } }
    byte_size { 100 }
    expires_at { 30.days.from_now }
  end
end
