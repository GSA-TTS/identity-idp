require 'rails_helper'

RSpec.feature 'Monthly gpo letter requests report' do
  it 'runs when there are not entries' do
    results_hash = JSON.parse(Reports::MonthlyGpoLetterRequestsReport.new.perform(Time.zone.today))
    expect(results_hash['total_letter_requests']).to eq(0)
    expect(results_hash['daily_letter_requests'].count).to eq(0)
  end

  it 'runs when there is one ftp' do
    LetterRequestsToGpoFtpLog.create(ftp_at: Time.zone.now.yesterday, letter_requests_count: 3)

    results_hash = JSON.parse(Reports::MonthlyGpoLetterRequestsReport.new.perform(Time.zone.today))
    expect(results_hash['total_letter_requests']).to eq(3)
    expect(results_hash['daily_letter_requests'].count).to eq(1)
  end

  it 'totals correctly when there are two ftps' do
    now = Time.zone.now
    LetterRequestsToGpoFtpLog.create(ftp_at: now.yesterday, letter_requests_count: 3)
    LetterRequestsToGpoFtpLog.create(ftp_at: now, letter_requests_count: 4)

    results_hash = JSON.parse(
      Reports::MonthlyGpoLetterRequestsReport.new.perform(
        Time.zone.today,
        start_time: now.yesterday,
        end_time: now.tomorrow,
      ),
    )
    expect(results_hash['total_letter_requests']).to eq(7)
    expect(results_hash['daily_letter_requests'].count).to eq(2)
  end

  it 'only reports on the current month' do
    yesterday = Time.zone.now.yesterday
    LetterRequestsToGpoFtpLog.create(ftp_at: yesterday - 31.days, letter_requests_count: 3)
    LetterRequestsToGpoFtpLog.create(ftp_at: yesterday, letter_requests_count: 4)

    results_hash = JSON.parse(Reports::MonthlyGpoLetterRequestsReport.new.perform(Time.zone.today))
    expect(results_hash['total_letter_requests']).to eq(4)
    expect(results_hash['daily_letter_requests'].count).to eq(1)
  end

  context 'when it runs at its scheduled time', timezone: 'UTC' do
    before do
      # Letters are uploaded at 10:00 UTC on working days
      LetterRequestsToGpoFtpLog.create(
        ftp_at: Time.zone.parse('2026-11-30 10:00'), letter_requests_count: 2,
      )
      LetterRequestsToGpoFtpLog.create(
        ftp_at: Time.zone.parse('2026-12-30 10:00'), letter_requests_count: 3,
      )
    end

    it 'reports the whole of the month that ended the day before' do
      LetterRequestsToGpoFtpLog.create(
        ftp_at: Time.zone.parse('2026-12-31 10:00'), letter_requests_count: 4,
      )
      travel_to Time.zone.parse('2027-01-01 00:00')

      results_hash = JSON.parse(
        Reports::MonthlyGpoLetterRequestsReport.new.perform(Time.zone.today),
      )
      expect(results_hash['total_letter_requests']).to eq(7)
      expect(results_hash['daily_letter_requests'].count).to eq(2)
    end

    it 'reports the month so far on other days' do
      travel_to Time.zone.parse('2026-12-31 00:00')

      results_hash = JSON.parse(
        Reports::MonthlyGpoLetterRequestsReport.new.perform(Time.zone.today),
      )
      expect(results_hash['total_letter_requests']).to eq(3)
      expect(results_hash['daily_letter_requests'].count).to eq(1)
    end
  end
end
