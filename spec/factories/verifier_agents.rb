FactoryBot.define do
  factory :verifier_agent do
    sequence(:dashboard_id) { |n| "roster-entry-#{n}" }
    team_uuid { 'team-uuid-1' }
    sequence(:name) { |n| "Sample Verifier #{n}" }
    location_id { 'LOC-0042' }
    expires_at { 6.months.from_now }
    trained_on { 1.month.ago.to_date }
    user { association :user, :fully_registered }
  end

  factory :verifier_agent_verification do
    verifier_agent
    agent_user { verifier_agent.user }
    location_id { verifier_agent.location_id }
    status { 'awaiting_subject' }
    expires_at { 30.minutes.from_now }
  end
end
