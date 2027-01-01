FactoryBot.define do
  factory :unlock_key do
    user
    key_check { SecureRandom.hex(32) }
    encrypted_key_password { 'encrypted' }
  end

  factory :webauthn_unlock_wrap do
    unlock_key
    webauthn_configuration { association(:webauthn_configuration, user: unlock_key.user) }
    encrypted_key { 'encrypted' }
  end
end
