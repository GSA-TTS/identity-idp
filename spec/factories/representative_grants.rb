FactoryBot.define do
  factory :representative_grant do
    transient do
      code { SecureRandom.alphanumeric(8).upcase }
    end

    representative { association :user, :proofed }
    representative_name { 'Dana Cruz' }
    issuer { SecureRandom.uuid }
    scopes { %w[records:read] }
    code_fingerprint { Pii::Fingerprinter.fingerprint(code) }
    expires_at { RepresentativeGrant::CODE_VALID_FOR.from_now }

    trait :approved do
      person { association :user, :proofed }
      person_name { 'Jordan Rivera' }
      approved_at { Time.zone.now }
      expires_at { 1.year.from_now }
      code_fingerprint { nil }
    end
  end
end
