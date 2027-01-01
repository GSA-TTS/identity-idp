FactoryBot.define do
  factory :agency_message do
    user
    issuer { SecureRandom.uuid }
    recipient { SecureRandom.uuid }
    template { 'letter-ready' }
    category { 'status' }
    idempotency_key { SecureRandom.uuid }
    request_digest { Digest::SHA256.hexdigest(SecureRandom.uuid) }
    envelopes { { SecureRandom.uuid => { 'v' => 1 } } }
    expires_at { AgencyMessage::TIME_TO_LIVE.from_now }
  end
end
