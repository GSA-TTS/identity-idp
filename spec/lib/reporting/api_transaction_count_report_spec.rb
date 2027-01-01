require 'rails_helper'
require 'reporting/api_transaction_count_report'

RSpec.describe Reporting::ApiTransactionCountReport do
  let(:time_range) { Date.new(2022, 1, 1).in_time_zone('UTC').all_month }
  let(:mock_results) do
    [
      { 'uuid' => '123', 'id' => '1', 'sp' => 'SP1' },
      { 'uuid' => '456', 'id' => '2', 'sp' => 'SP2' },
      { 'uuid' => '789', 'id' => '3', 'sp' => 'SP3' },
    ]
  end

  subject(:report) { Reporting::ApiTransactionCountReport.new(time_range:) }

  before do
    allow(report).to receive(:true_id_table).and_return([10, mock_results])
    allow(report).to receive(:true_id_selfie_table).and_return([11, mock_results])
    allow(report).to receive(:instant_verify_table).and_return([15, mock_results])
    allow(report).to receive(:socure_table).and_return([25, mock_results])
    allow(report).to receive(:socure_docv_selfie_table).and_return([26, mock_results])
    allow(report).to receive(:socure_kyc_table).and_return([30, mock_results])
    allow(report).to receive(:threat_metrix_idv_table).and_return([45, mock_results])
    allow(report).to receive(:threat_metrix_auth_only_table).and_return([50, mock_results])
    allow(report).to receive(:ln_emailage_table).and_return([60, mock_results])
    allow(report).to receive(:gpo_table).and_return([70, mock_results])
    allow(report).to receive(:aamva_table).and_return([80, mock_results])
    allow(report).to receive(:socure_phonerisk_table).and_return([90, mock_results])
    allow(report).to receive(:ln_phonefinder_table).and_return([90, mock_results])
  end

  describe '#api_transaction_count' do
    it 'returns an array with correct headers and values' do
      table = report.api_transaction_count

      expect(table).to be_an(Array)
      expect(table.size).to eq(2)

      header_row = table.first
      data_row = table.last

      expect(header_row).to eq(
        [
          'Week',
          'True ID',
          'True ID (Selfie)',
          'Instant verify',
          'Socure (DocV)',
          'Socure (DocV - Selfie)',
          'Socure (KYC)',
          'Threat Metrix (IDV)',
          'Threat Metrix (Auth Only)',
          'LN Emailage',
          'GPO',
          'AAMVA',
          'Socure PhoneRisk',
          'LN Phone Finder',
        ],
      )

      expect(data_row.first).to eq("#{time_range.begin.to_date} - #{time_range.end.to_date}")
      expect(data_row[1..]).to eq([10, 11, 15, 25, 26, 30, 45, 50, 60, 70, 80, 90, 90])
    end
  end

  describe '#to_csvs' do
    it 'generates valid CSV output' do
      csvs = report.to_csvs

      expect(csvs).to be_an(Array)
      expect(csvs.size).to eq(1)

      csv = csvs.first

      # Check for all column headers in the CSV
      expected_headers = [
        'Week',
        'True ID',
        'True ID (Selfie)',
        'Instant verify',
        'Socure (DocV)',
        'Socure (DocV - Selfie)',
        'Socure (KYC)',
        'Threat Metrix (IDV)',
        'Threat Metrix (Auth Only)',
        'LN Emailage',
        'GPO',
        'AAMVA',
        'Socure PhoneRisk',
        'LN Phone Finder',
      ].join(',')

      expect(csv).to include(expected_headers)
      expect(csv).to include("#{time_range.begin.to_date} - #{time_range.end.to_date}")
      expect(csv).to include('10,11,15,25,26,30,45,50,60,70,80,90,90')
    end
  end

  describe '#as_emailable_reports' do
    it 'returns a valid emailable report object' do
      reports = report.as_emailable_reports

      expect(reports).to be_an(Array)
      expect(reports.first).to be_a(Reporting::EmailableReport)
      expect(reports.first.filename).to eq('api_transaction_count_report')
      expect(reports.first.table).to eq(report.api_transaction_count)
    end
  end

  context 'with a Cloudwatch client' do
    let(:unstubbed_report) { Reporting::ApiTransactionCountReport.new(time_range:) }
    let(:cloudwatch_client) { instance_double(Reporting::CloudwatchClient) }
    let(:queries) { [] }

    before do
      allow(unstubbed_report).to receive(:cloudwatch_client).and_return(cloudwatch_client)
      allow(cloudwatch_client).to receive(:fetch) do |query:, **|
        queries << query
        raise 'MalformedQueryException' if query.include?('gpo_confirmation_upload')
        mock_results
      end
    end

    it 'sends queries without curly quotes or a comma before the next command' do
      unstubbed_report.api_transaction_count

      expect(queries.length).to eq(13)
      expect(queries).to all(be_ascii_only)
      queries.each { |query| expect(query).to_not match(/,\s*\|/) }
    end

    it 'shows that a query failed instead of a count of zero' do
      header_row, data_row = unstubbed_report.api_transaction_count

      expect(header_row.zip(data_row).to_h).to include(
        'GPO' => 'Query failed',
        'AAMVA' => 3,
        'Threat Metrix (Auth Only)' => 3,
      )
    end
  end

  describe 'queries' do
    it 'quotes event names with straight quotes' do
      expect(report.send(:aamva_query)).to include(
        "['IdV: doc auth verify proofing results', 'idv_state_id_validation']",
      )
    end

    it 'does not end the list of fields with a comma' do
      expect(report.send(:threat_metrix_auth_only_query)).to_not match(/,\s*\|/)
    end
  end
end
