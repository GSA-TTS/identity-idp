require 'rails_helper'

RSpec.describe Reports::DecommissionNotice do
  let(:report) { Class.new { include Reports::DecommissionNotice }.new }

  subject(:notice) { Capybara.string(report.decommission_notice) }

  before do
    allow(IdentityConfig.store).to receive(:decommissioned_reports_notice_date)
      .and_return('November 1, 2026')
  end

  it 'gives the date the decommissioning starts' do
    expect(notice).to have_content(
      'This automated report is being decommissioned, starting November 1, 2026.',
    )
  end

  it 'links to the partner portal over https' do
    expect(notice).to have_link('partner portal', href: 'https://portal.login.gov')
  end
end
