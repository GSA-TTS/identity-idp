require 'rails_helper'

RSpec.describe Reports::BaseReport do
  subject(:report) { Reports::BaseReport.new }

  before do
    allow(Identity::Hostdata).to receive(:env).and_return('test')
  end

  describe '#transaction_with_timeout' do
    let(:rails_env) { ActiveSupport::StringInquirer.new('production') }
    let(:report_timeout) { 999 }

    before do
      allow(IdentityConfig.store).to receive(:report_timeout).and_return(report_timeout)
    end

    it 'sets the statement_timeout inside a transaction' do
      result = report.send(:transaction_with_timeout, rails_env) do
        ActiveRecord::Base.connection.execute('SHOW statement_timeout')
      end

      expect(result.first['statement_timeout']).to eq("#{report_timeout}ms")
    end
  end

  describe '#tables_report_email' do
    let(:arguments) { { to: 'team@example.com', subject: 'Current', reports: [] } }

    it 'uses only the current arguments while the NDS version is turned off' do
      expect(ReportMailer).to receive(:tables_report).with(**arguments)

      report.send(:tables_report_email, **arguments, nds: -> { raise 'must not be called' })
    end

    it 'replaces the arguments that differ when the NDS version is turned on' do
      allow(IdentityConfig.store).to receive(:nds_report_emails_enabled).and_return(true)
      expect(NDS::ReportMailer).to receive(:tables_report)
        .with(**arguments, subject: 'NDS', summary_table_count: 2)

      report.send(
        :tables_report_email,
        **arguments,
        nds: -> { { subject: 'NDS', summary_table_count: 2 } },
      )
    end
  end

  describe '#nds_preamble' do
    it 'names the environment when it is not production' do
      expect(report.nds_preamble).to include('Non-Production Report').and(include('test'))
    end

    it 'is empty in production' do
      expect(report.nds_preamble(env: 'prod')).to be_blank
    end

    it 'links to the explainer for monthly metrics' do
      expect(report.nds_preamble(env: 'prod', monthly_metrics: true))
        .to include('monthly-key-metrics-explainer')
    end
  end

  describe '#generate_s3_paths' do
    let(:report_name) { 'abc_proofing_events' }
    let(:extension) { 'csv' }
    let(:timestamp) { Time.utc(2026, 4, 1, 13, 0, 0) }

    it 'generates the default date-based timestamped path and stable latest path' do
      latest_path, timestamped_path = report.send(
        :generate_s3_paths,
        report_name,
        extension,
        now: timestamp,
      )

      expect(latest_path).to eq('test/abc_proofing_events/latest.abc_proofing_events.csv')
      expect(timestamped_path).to eq(
        'test/abc_proofing_events/2026/2026-04-01.abc_proofing_events.csv',
      )
    end

    it 'generates an hourly timestamped path without changing the latest path' do
      latest_path, timestamped_path = report.send(
        :generate_s3_paths,
        report_name,
        extension,
        now: timestamp,
        timestamp_format: '%F.%H',
      )

      expect(latest_path).to eq('test/abc_proofing_events/latest.abc_proofing_events.csv')
      expect(timestamped_path).to eq(
        'test/abc_proofing_events/2026/2026-04-01.13.abc_proofing_events.csv',
      )
    end
  end
end
