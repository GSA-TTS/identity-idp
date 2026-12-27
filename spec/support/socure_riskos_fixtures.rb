# Responses from the RiskOS Evaluation API. They were captured from Socure's sandbox, then trimmed.
module SocureRiskosFixtures
  # @param [Symbol] name of a file in spec/fixtures/socure_riskos
  # @return [Hash] a new copy each time, so that specs can change it
  def self.evaluation(name)
    JSON.parse(Rails.root.join('spec', 'fixtures', 'socure_riskos', "#{name}.json").read)
  end

  # @param [Hash{String => String}] files names, including folders, and contents
  # @return [String] a ZIP file like the one RiskOS returns for an evaluation's documents
  def self.zip(files)
    Zip::OutputStream.write_buffer do |stream|
      files.each do |name, content|
        stream.put_next_entry(name)
        stream.write(content)
      end
    end.string
  end
end
