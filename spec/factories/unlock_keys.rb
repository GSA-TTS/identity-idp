FactoryBot.define do
  factory :unlock_key do
    user
    key_check { SecureRandom.hex(32) }
    encrypted_key_password { 'encrypted' }
  end
end
