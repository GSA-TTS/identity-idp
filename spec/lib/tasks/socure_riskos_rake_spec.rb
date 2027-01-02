require 'rails_helper'
require 'rake'

RSpec.describe 'socure_riskos rake tasks', type: :task do
  let(:evaluation_url) { 'https://riskos.sandbox.socure.test/api/evaluation' }

  before do
    Rake.application.rake_require 'tasks/socure_riskos'
    Rake::Task.define_task(:environment)
    allow(IdentityConfig.store).to receive_messages(
      socure_riskos_docv_use_case_key_id_only: 'id_only',
      socure_riskos_docv_use_case_key_id_w_selfie: '',
    )
  end

  def stub_evaluation(fixture)
    stub_request(:post, evaluation_url).to_return(
      status: 200,
      body: SocureRiskosFixtures.evaluation(fixture).to_json,
      headers: { 'Content-Type' => 'application/json' },
    )
  end

  describe 'socure_riskos:check_flows' do
    subject(:task) { Rake::Task['socure_riskos:check_flows'].execute }

    it 'starts a capture with each configured flow and skips the others' do
      stub_evaluation(:docv_paused)

      expect { task }.to output(<<~STR).to_stdout
        OK socure_riskos_docv_use_case_key_id_only
        SKIPPED socure_riskos_docv_use_case_key_id_w_selfie: not configured, so these captures use the legacy API
      STR
      expect(WebMock).to(
        have_requested(:post, evaluation_url).once.with do |request|
          config = JSON.parse(request.body).dig('data', 'individual', 'docv', 'config')
          expect(config['use_case_key']).to eq('id_only')
        end,
      )
    end

    it 'fails when RiskOS does not know the flow, even though it answers with HTTP 200' do
      stub_evaluation(:docv_request_failed)

      expect { task }.to raise_error(SystemExit)
        .and output(/FAILED socure_riskos_docv_use_case_key_id_only: Invalid Request \(400\)/)
        .to_stdout.and output(/did not accept every flow/).to_stderr
    end
  end
end
