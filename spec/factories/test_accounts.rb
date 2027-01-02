FactoryBot.define do
  factory :test_account do
    user
    identity_key { 'payment_plan' }
    owner { 'agency.tester' }
    enrolled_by { 'login.operator' }
    reason { 'LG-1' }
    expires_at { 30.days.from_now }
  end
end
