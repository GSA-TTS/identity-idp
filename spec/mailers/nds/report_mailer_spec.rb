require 'rails_helper'
require 'simple_xlsx_reader'

RSpec.describe NDS::ReportMailer, type: :mailer do
  let(:user) { build(:user) }
  let(:email_address) { user.email_addresses.first }

  describe '#deleted_user_accounts_report' do
    let(:mail) do
      NDS::ReportMailer.deleted_user_accounts_report(
        email: email_address.email,
        name: 'my name',
        issuers: %w[issuer1 issuer2],
        data: 'data',
      )
    end

    it_behaves_like 'a system email', synchronous_only: true

    it 'sends to the current email' do
      expect(mail.to).to eq [email_address.email]
    end

    it 'renders the subject' do
      expect(mail.subject).to eq t('report_mailer.deleted_accounts_report.subject')
    end

    it 'renders the body' do
      expect(mail.html_part.body).to have_content('my name')
      expect(mail.html_part.body).to have_content('issuer1')
      expect(mail.html_part.body).to have_content('issuer2')
    end

    it 'includes the decommission date and partner portal link in the warning' do
      warning = Capybara.string(mail.html_part.body.decoded).find('table.usa-alert--warning')
      expect(warning).to have_text(IdentityConfig.store.decommissioned_reports_notice_date)
      expect(warning).to have_link('partner portal', href: 'https://portal.login.gov')
    end
  end

  describe '#warn_error' do
    let(:error) { RuntimeError.new('this is my test message') }
    let(:env) { ActiveSupport::StringInquirer.new('prod') }

    let(:mail) do
      NDS::ReportMailer.warn_error(
        email: 'test@example.com',
        error: error,
        env: env,
      )
    end

    it 'puts the rails env and error in a plaintext email', aggregate_failures: true do
      expect(mail.html_part).to be_nil

      expect(mail.subject).to include('prod')
      expect(mail.subject).to include('RuntimeError')

      expect(mail.mime_type).to eq('text/plain')
      expect(mail.attachments).to be_empty
      expect(mail.body.decoded).to include("Message:\nthis is my test")
    end
  end

  describe '#tables_report' do
    let(:decommission_notice) { false }
    let(:env) { 'prod' }
    let(:attachment_format) { :csv }

    let(:first_table) do
      [
        ['Some', 'String'],
        ['a', 'b'],
        ['c', 'd'],
      ]
    end

    let(:second_table) do
      [
        ['Int', 'Float'],
        [1, 0.5],
        [2, 1.5],
        [3, Float::NAN],
      ]
    end

    let(:third_table) do
      [
        ['Float As Percent', 'Gigantic Int', 'Float'],
        ['Row 1', 100_000_000, 1.0],
        ['Row 2', 123_456_789, 1.5],
      ]
    end

    let(:mail) do
      NDS::ReportMailer.tables_report(
        to: 'foo@example.com',
        bcc: 'test_bcc@example.com',
        cc: 'test_cc@example.com',
        subject: 'My Report',
        message: 'My Report - Today',
        decommission_notice:,
        env: env,
        attachment_format: attachment_format,
        reports: [
          Reporting::EmailableReport.new(table: first_table),
          Reporting::EmailableReport.new(
            table: second_table,
            float_as_percent: true,
            title: 'Custom Table 2',
          ),
          Reporting::EmailableReport.new(
            table: third_table,
            float_as_percent: false,
            title: 'Custom Table 3 With Very Long Name',
          ),
        ],
      )
    end

    it 'omits the warning for continuing reports' do
      expect(mail.html_part.body.decoded).not_to include('partners@login.gov')
    end

    context 'when the report is too large to email in full' do
      let(:first_table) do
        [%w[Period Total Change Share]] + 100.times.map { |i| ["Period #{i}", i, i, 0.5] }
      end

      it 'stacks wide rows, limits the preview and retains the full attachment' do
        doc = Capybara.string(mail.html_part.decoded)
        expect(doc).to have_css('.email-report__field', text: 'Period 0')
        expect(doc).not_to have_text('Period 99')
        expect(CSV.parse(mail.attachments.first.read).last.first).to eq('Period 99')
      end
    end

    context 'when the report is being retired' do
      let(:decommission_notice) { true }

      it 'places the portal notice between the preamble and the data' do
        doc = Capybara.string(mail.html_part.body.decoded)
        warning = doc.find('p.email-alert-intro + table.usa-alert--warning')
        expect(warning).to have_text(IdentityConfig.store.decommissioned_reports_notice_date)
        expect(warning).to have_link('partner portal', href: 'https://portal.login.gov')
        expect(warning).to have_link('partners@login.gov', href: 'mailto:partners@login.gov')
        expect(doc).to have_css('.usa-alert--warning ~ .email-card table.usa-table', count: 2)
        expect(doc).to have_css('.usa-alert--warning ~ .email-card .email-report__field', count: 6)
      end
    end

    it 'sets bcc recipients' do
      expect(mail.bcc).to eq(['test_bcc@example.com'])
    end

    it 'sets cc recipients' do
      expect(mail.cc).to eq(['test_cc@example.com'])
    end

    it 'does not attach the Login.gov logo' do
      expect(mail.attachments.map(&:filename)).to_not include('logo.png')
    end

    it 'renders the tables in HTML', aggregate_failures: true do
      doc = Nokogiri::HTML(mail.html_part.body.to_s)

      expect(doc.css('h2').map(&:text))
        .to eq(['Table 1', 'Custom Table 2', 'Custom Table 3 With Very Long Name'])

      _first_table, percent_table = doc.css('table.usa-table')
      headings = percent_table.css('th.table-number').map { |th| th.text.strip }
      expect(headings).to eq(['Int', 'Float'])

      percent_cell = percent_table.at_css('tbody tr:nth-child(1) td:last-child')
      expect(percent_cell.text.strip).to eq('50.00%')
      expect(percent_cell['class']).to eq('table-number')

      percent_exceeding_100_cell = percent_table.at_css('tbody tr:nth-child(2) td:last-child')
      expect(percent_exceeding_100_cell.text.strip).to eq('150.00%')
      expect(percent_exceeding_100_cell['class']).to eq('table-number')

      percent_float_nan_cell = percent_table.at_css('tbody tr:nth-child(3) td:last-child')
      expect(percent_float_nan_cell.text.strip).to eq('Not available')
      expect(percent_float_nan_cell['class']).to eq('table-number')

      fields = doc.css('.email-report__field').map { |field| field.text.squish }
      expect(fields).to eq(
        ['Float As Percent Row 1', 'Gigantic Int 100,000,000', 'Float 1.0',
         'Float As Percent Row 2', 'Gigantic Int 123,456,789', 'Float 1.5'],
      )
    end

    context 'with a date range in the column heading' do
      let(:first_table) do
        [['Report Timeframe', '2026-12-01 to 2026-12-31'], ['Generated', '2026-12-15']]
      end

      it 'lets the range wrap between dates without breaking either date' do
        doc = Nokogiri::HTML(mail.html_part.decoded)
        dates = doc.css('th span[style*="white-space: nowrap"]')
        expect(dates.map(&:text)).to eq(['2026-12-01', '2026-12-31'])
        Premailer::Rails::Hook.perform(mail.message)
        expect(mail.text_part.decoded).to include('2026-12-01 to 2026-12-31')
      end
    end

    context 'with attachment_format: :csv' do
      let(:attachment_format) { :csv }

      it 'renders each table as a separate CSV', aggregate_failures: true do
        expect(mail.attachments.map(&:filename)).to eq(
          [
            'table-1.csv',
            'custom-table-2.csv',
            'custom-table-3-with-very-long-name.csv',
          ],
        )

        tables = mail.attachments.map { |a| CSV.parse(a.read) }

        expect(tables).to eq(
          [first_table, second_table, third_table]
            .map { |table| table.map { |row| row.map(&:to_s) } },
        )
      end
    end

    context 'with attachment_format: :xlsx' do
      let(:attachment_format) { :xlsx }

      it 'combines all the tables into one .xlsx', aggregate_failures: true do
        expect(mail.attachments.size).to eq(1)

        attachment = mail.attachments.first
        expect(attachment.filename).to eq('report.xlsx')

        xlsx = SimpleXlsxReader.parse(attachment.read)
        expect(xlsx.sheets.map(&:name)).to(
          eq(['Table 1', 'Custom Table 2', 'Custom Table 3 With Very Long N']),
          'truncates sheet names to fit within 31-byte XLSX limit',
        )

        expect(xlsx.sheets.first.rows.to_a).to eq(first_table)
      end
    end

    context 'another attachment format' do
      let(:attachment_format) { :pdf }

      it 'throws' do
        expect { mail.read }.to raise_error(ArgumentError, 'unknown attachment_format=pdf')
      end
    end
  end
end
