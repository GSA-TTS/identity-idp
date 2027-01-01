FactoryBot.define do
  factory :sign_in_approval_request do
    transient do
      shown_number { '123456' }
    end

    user
    uuid { SecureRandom.uuid }
    status { SignInApprovalRequest::PENDING }
    number_fingerprint { Pii::Fingerprinter.fingerprint("#{uuid}:#{shown_number}") }
    webauthn_challenge { SecureRandom.urlsafe_base64(32) }
    expires_at { 10.minutes.from_now }

    trait :approved do
      status { SignInApprovalRequest::APPROVED }
    end
  end
end
