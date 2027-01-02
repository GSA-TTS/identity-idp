FactoryBot.define do
  factory :app_push_device do
    user
    device { association(:device, user:) }
    platform { 'ios' }
    environment { 'production' }
    token { SecureRandom.hex(32) }
    kinds { AppPushDevice::KINDS }

    trait :android do
      platform { 'android' }
      token { "#{SecureRandom.alphanumeric(22)}:APA91b#{SecureRandom.alphanumeric(134)}" }
    end
  end
end
