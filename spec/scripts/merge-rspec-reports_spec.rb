require 'spec_helper'
require 'json'
require 'open3'
require 'tmpdir'

RSpec.describe 'scripts/merge-rspec-reports' do
  around do |example|
    Dir.mktmpdir { |dir| Dir.chdir(dir) { example.run } }
  end

  let(:script) { File.expand_path('../../scripts/merge-rspec-reports', __dir__) }

  def write_report(name, examples, failure_count: 0)
    FileUtils.mkdir_p('rspec_json')
    File.write(
      "rspec_json/#{name}.json",
      {
        examples: examples.map { |id, run_time| { id:, run_time: } },
        summary: {
          example_count: examples.size,
          failure_count:,
          pending_count: 0,
          errors_outside_of_examples_count: 0,
        },
      }.to_json,
    )
  end

  it 'adds up the results and the time each spec file took' do
    write_report(1, { './spec/b_spec.rb[1:1]' => 1.5, './spec/b_spec.rb[1:2]' => 2 })
    write_report(2, { './spec/a_spec.rb[1:1]' => 4 }, failure_count: 1)

    output, status = Open3.capture2e(script)

    expect(status).to be_success, output
    expect(JSON.parse(File.read('rspec_json/rspec.json'))['summary']).to eq(
      'example_count' => 3,
      'failure_count' => 1,
      'pending_count' => 0,
      'errors_outside_of_examples_count' => 0,
    )
    timings = JSON.parse(File.read('knapsack_rspec_report.json'))
    expect(timings.to_a).to eq([['spec/a_spec.rb', 4], ['spec/b_spec.rb', 3.5]])
  end

  it 'fails when there are no reports, so a missing result is never read as a pass' do
    _output, status = Open3.capture2e(script)

    expect(status).not_to be_success
  end
end
