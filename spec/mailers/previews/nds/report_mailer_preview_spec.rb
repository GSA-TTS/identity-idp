require 'rails_helper'
require 'simple_xlsx_reader'
require_relative '../report_mailer_preview'
require_relative './report_mailer_preview'

RSpec.describe NDS::ReportMailerPreview do
  described_class.emails.without('warn_error').each do |email|
    it "renders the NDS version of #{email}" do
      expect(described_class.call(email).html_part.body).to have_css('.email-shell h1', count: 1)
    end
  end

  it 'sends the NDS version of warn_error as plain text without attachments' do
    mail = described_class.call('warn_error')

    expect(mail.subject).to include('Service providers missing from configuration')
    expect(mail.mime_type).to eq('text/plain')
    expect(mail.attachments).to be_empty
  end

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
