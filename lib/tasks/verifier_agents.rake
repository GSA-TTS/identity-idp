# frozen_string_literal: true

namespace :verifier_agents do
  # rake verifier_agents:review[30]
  desc 'CSV of in-person verifications by agent and location, for review'
  task :review, [:days] => :environment do |_task, args|
    days = (args[:days] || 30).to_i
    puts VerifierAgents::ReviewReport.new(time_range: days.days.ago..Time.zone.now).to_csv
  end
end
