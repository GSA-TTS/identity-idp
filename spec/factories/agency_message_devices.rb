FactoryBot.define do
  factory :agency_message_device do
    transient do
      private_key { OpenSSL::PKey::EC.generate('prime256v1') }
    end

    user
    issuer { SecureRandom.uuid }
    public_key { SealedEnvelope.public_jwk(JWT::JWK.new(private_key).export) }
    key_thumbprint { SealedEnvelope.thumbprint(public_key) }
  end
end
