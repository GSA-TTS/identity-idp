# Responses from the RiskOS Evaluation API. They were captured from Socure's sandbox, then trimmed.
module SocureRiskosFixtures
  # @param [Symbol] name of a file in spec/fixtures/socure_riskos
  # @return [Hash] a new copy each time, so that specs can change it
  def self.evaluation(name)
    JSON.parse(Rails.root.join('spec', 'fixtures', 'socure_riskos', "#{name}.json").read)
  end
end
