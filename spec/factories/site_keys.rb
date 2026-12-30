FactoryBot.define do
  factory :site_key do
    user
    encrypted_private_key { 'encrypted' }
  end
end
