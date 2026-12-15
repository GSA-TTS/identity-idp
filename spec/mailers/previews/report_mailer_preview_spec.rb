require 'rails_helper'
require 'simple_xlsx_reader'
require_relative './report_mailer_preview'

RSpec.describe ReportMailerPreview do
  it_behaves_like 'a mailer preview'

  it 'keeps the monthly totals below the clipping budget after inlining the email CSS' do
    mail = described_class.new.monthly_key_metrics_report.message
    Premailer::Rails::Hook.perform(mail)
    html = mail.html_part.decoded
    expect(html).to have_css('table.usa-alert--info img')
    expect(html).to have_css('.email-card__content[style]')
    expect(html.bytesize).to be < 90.kilobytes
    workbook = SimpleXlsxReader.parse(mail.attachments['report.xlsx'].read)
    expect(workbook.sheets.size).to eq(8)
    expect(workbook.sheets.first.rows.to_a.length).to be > 2
  end
end
