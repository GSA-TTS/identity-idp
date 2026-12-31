FactoryBot.define do
  factory :verifier_agent do
    sequence(:dashboard_id) { |n| "roster-entry-#{n}" }
    team_uuid { 'team-uuid-1' }
    sequence(:name) { |n| "Sample Verifier #{n}" }
    location_id { 'LOC-0042' }
    expires_at { 6.months.from_now }
    user { association :user, :fully_registered }
  end
end
