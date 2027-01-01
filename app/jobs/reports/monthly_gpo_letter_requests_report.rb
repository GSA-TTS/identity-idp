# frozen_string_literal: true

require 'identity/hostdata'

module Reports
  class MonthlyGpoLetterRequestsReport < BaseReport
    REPORT_NAME = 'monthly-usps-letter-requests-report'

    # Runs just after midnight, before that day's letters are sent, so it reports the month of
    # the day before. The run on the 1st reports the whole of the month that just ended.
    def perform(date, start_time: nil, end_time: nil)
      report_day = date.to_date.yesterday
      start_time ||= report_day.beginning_of_month.beginning_of_day
      end_time ||= report_day.end_of_day

      daily_results = transaction_with_timeout do
        ::LetterRequestsToGpoFtpLog.where(ftp_at: start_time..end_time)
      end
      totals = calculate_totals(daily_results)
      save_report(
        REPORT_NAME,
        {
          total_letter_requests: totals,
          daily_letter_requests: daily_results,
        }.to_json,
        extension: 'json',
      )
    end

    private

    def calculate_totals(daily_results)
      daily_results.reduce(0) { |sum, rec| sum + rec['letter_requests_count'].to_i }
    end
  end
end
