require 'rails_helper'

RSpec.describe Reports::ApiTransactionCountReport do
  let(:report_date) { Time.zone.local(2026, 12, 30).end_of_day }
  let(:reports) do
    [
      Reporting::EmailableReport.new(
        title: 'API transactions',
        filename: 'api_transactions',
        table: [%w[Vendor Count], ['AAMVA', 1]],
      ),
    ]
  end

  subject(:job) { described_class.new(report_date) }

  before do
    travel_to report_date
    allow(job).to receive_messages(reports:, emails: ['team@example.com'], upload_to_s3: nil)
  end

  it 'emails the report' do
    expect(ReportMailer).to receive(:tables_report).with(
      to: ['team@example.com'],
      subject: 'API Transaction Count Report - 2026-12-30',
      reports:,
      message: job.preamble,
      attachment_format: :csv,
    ).and_call_original

    job.perform(report_date)
  end

  it 'sends the NDS version when it is turned on' do
    allow(IdentityConfig.store).to receive(:nds_report_emails_enabled).and_return(true)
    expect(NDS::ReportMailer).to receive(:tables_report).with(
      to: ['team@example.com'],
      subject: 'API transactions · 2026-12-20 to 2026-12-26',
      reports:,
      message: job.nds_preamble,
      attachment_format: :csv,
    ).and_call_original

    job.perform(report_date)
  end
end
