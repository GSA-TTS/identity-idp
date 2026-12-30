class ReportMailerPreview < ActionMailer::Preview
  def deleted_user_accounts_report
    data = <<~CSV
      2023-01-01T:00:00:00Z,00000000-0000-0000-0000-000000000000
    CSV

    mailer.deleted_user_accounts_report(
      email: 'test@example.com',
      name: 'Example Partner',
      issuers: ['test-sp-1', 'test-sp-2'],
      data:,
    )
  end

  def warn_error
    mailer.warn_error(
      email: 'test@example.com',
      error: ServiceProviderSeeder::ExtraServiceProviderError.new(
        'Extra service providers found in DB: a, b, c',
      ),
    )
  end

  def ab_tests_report
    report = Reports::AbTestsReport.new(Time.zone.now).ab_tests_report(
      AbTest.new(
        experiment_name: 'reCAPTCHA at Sign-In',
        persist: true,
        max_participants: 10_000,
        report: {
          email: 'email@example.com',
          queries: [
            {
              title: 'Sign in success rate by CAPTCHA validation performed',
              query: <<~QUERY,
                fields properties.event_properties.captcha_validation_performed as `Captcha Validation Performed`
                | filter name = 'Email and Password Authentication'
                | stats avg(properties.event_properties.success)*100 as `Success Percent` by `Captcha Validation Performed`
                | sort `Captcha Validation Performed` asc
              QUERY
              row_labels: ['Validation Not Performed', 'Validation Performed'],
            },
          ],
        },
      ),
    )

    stub_cloudwatch_client(
      report,
      data: [
        { 'Captcha Validation Performed' => '0', 'Success Percent' => '90.18501' },
        { 'Captcha Validation Performed' => '1', 'Success Percent' => '85.68103' },
      ],
    )

    tables_report_email(
      to: 'email@example.com',
      subject: "A/B Tests Report - reCAPTCHA at Sign-In - #{Time.zone.now.to_date}",
      message: [
        "A/B Tests Report - reCAPTCHA at Sign-In - #{Time.zone.now.to_date}",
        report.participants_message,
      ].compact,
      reports: report.as_emailable_reports,
      attachment_format: :csv,
      nds: -> do
        {
          subject: "reCAPTCHA at Sign-In test results · #{Time.zone.today}",
          message: report.participants_message,
        }
      end,
    )
  end

  def monthly_key_metrics_report
    monthly_key_metrics_report = Reports::MonthlyKeyMetricsReport.new(Time.zone.yesterday)

    stub_cloudwatch_client(monthly_key_metrics_report.proofing_rate_report)
    stub_cloudwatch_client(monthly_key_metrics_report.monthly_idv_report)

    tables_report_email(
      to: 'test@example.com',
      subject: "Example Key Metrics Report - #{Time.zone.now.to_date}",
      message: monthly_key_metrics_report.preamble,
      attachment_format: :xlsx,
      reports: monthly_key_metrics_report.reports,
      nds: -> do
        {
          subject: "#{APP_NAME} key metrics · #{Time.zone.yesterday.strftime('%B %Y')}",
          message: monthly_key_metrics_report.nds_preamble(monthly_metrics: true),
          summary_table_count: 2,
          summary_description: 'This email shows active users and all-time user totals.',
        }
      end,
    )
  end

  def protocols_report
    date = Time.zone.yesterday
    report = Reports::ProtocolsReport.new.tap { |r| r.report_date = date }

    stub_cloudwatch_client(report.send(:report))

    tables_report_email(
      to: 'test@example.com',
      subject: "Weekly Protocols Report - #{date}",
      message: "Report: protocols-report #{date}",
      attachment_format: :csv,
      reports: report.send(:weekly_protocols_emailable_reports),
    )
  end

  def fraud_metrics_report
    fraud_metrics_report = Reports::FraudMetricsReport.new(Time.zone.yesterday)

    stub_cloudwatch_client(fraud_metrics_report.fraud_metrics_lg99_report)

    tables_report_email(
      to: 'test@example.com',
      subject: "Example Fraud Key Metrics Report - #{Time.zone.now.to_date}",
      message: fraud_metrics_report.preamble,
      attachment_format: :xlsx,
      reports: fraud_metrics_report.reports,
      nds: -> { { message: fraud_metrics_report.nds_preamble } },
    )
  end

  def identity_verification_outcomes_report
    identity_verification_outcomes_report = Reports::IdentityVerificationOutcomesReport.new(
      Time.zone.yesterday,
    )

    stub_cloudwatch_client(
      identity_verification_outcomes_report.identity_verification_outcomes_report,
    )

    tables_report_email(
      to: 'test@example.com',
      subject: "Example Identity Verification Outcomes Report - #{Time.zone.now.to_date}",
      message: identity_verification_outcomes_report.preamble,
      attachment_format: :csv,
      reports: identity_verification_outcomes_report.reports,
      nds: -> { { message: identity_verification_outcomes_report.nds_preamble } },
    )
  end

  def sp_registration_funnel_report
    require 'reporting/sp_registration_funnel_report'

    mock_issuers = ['test_issuer']
    mock_agency = 'Test_agency'
    date    = Time.zone.yesterday.end_of_day

    builder = Reporting::SpRegistrationFunnelReport.new(
      issuers: mock_issuers,
      time_range: date.beginning_of_week(:sunday).prev_occurring(:sunday).all_week(:sunday),
      agency_abbreviation: mock_agency,
    )
    stub_cloudwatch_client(builder)

    tables_report_email(
      to: 'test@example.com',
      bcc: 'bcc@example.com',
      subject: "Example #{mock_agency} Registration Funnel Report - #{Time.zone.now.to_date}",
      message: "Report: #{mock_agency} Registration Funnel Report - #{date.to_date}",
      attachment_format: :csv,
      reports: builder.as_emailable_reports,
    )
  end

  def sp_fraud_metrics_report
    require 'reporting/sp_fraud_metrics_lg99_report'

    date    = Time.zone.yesterday.end_of_day
    issuers = ['issuer1']
    agency  = 'Test_Agency'

    builder = Reporting::SpFraudMetricsLg99Report.new(
      time_range: date.all_month,
      issuers: issuers,
      agency_abbreviation: agency,
    )

    stub_cloudwatch_client(builder)

    tables_report_email(
      to: 'test@example.com',
      bcc: 'bcc@example.com',
      subject: "#{agency} Fraud Metric Report - #{date.to_date}",
      message: "Report: #{agency} Fraud Metric Report - #{date.to_date}",
      attachment_format: :csv,
      reports: builder.as_emailable_reports,
    )
  end

  def api_transaction_count_report
    api_transaction_count_report = Reports::ApiTransactionCountReport.new(Time.zone.yesterday)

    data = [
      ['UUID', 'trans', 'vendor'],
      [1111, 'b', 'instantVeryfy'],
      [2222, 'd', 'idv'],
    ]

    stub_cloudwatch_client(api_transaction_count_report.api_transaction_count_report, data: data)

    tables_report_email(
      to: 'test@example.com',
      subject: "API Transaction Count Report - #{Time.zone.now.to_date}",
      message: api_transaction_count_report.preamble,
      attachment_format: :csv,
      reports: api_transaction_count_report.reports,
      nds: -> { { message: api_transaction_count_report.nds_preamble } },
    )
  end

  def sp_verification_report
    require 'reporting/sp_verification_report'

    date    = Time.zone.yesterday.end_of_day
    issuers = ['issuer1']
    agency_abbreviation = 'TSTAGNCY'

    builder = Reporting::SpVerificationReport.new(
      time_range: date.beginning_of_week(:sunday).prev_occurring(:sunday).all_week(:sunday),
      issuers: issuers,
      agency_abbreviation: agency_abbreviation,
    )
    stub_cloudwatch_client(builder)

    tables_report_email(
      to: 'test@example.com',
      bcc: 'bcc@example.com',
      subject: "#{agency_abbreviation} Verification Report - #{date.to_date}",
      message: "Report: #{agency_abbreviation} Verification Report - #{date.to_date}",
      attachment_format: :csv,
      reports: builder.as_emailable_reports,
    )
  end

  def sp_verification_demographics_report
    require 'reporting/sp_verification_demographics_report'

    mock_issuers = ['test_issuer']
    mock_agency = 'Test_agency'
    date    = Time.zone.yesterday.end_of_day

    builder = Reporting::SpVerificationDemographicsReport.new(
      issuers: mock_issuers,
      time_range: date.beginning_of_week(:sunday).prev_occurring(:sunday).all_week(:sunday),
      agency_abbreviation: mock_agency,
    )
    stub_cloudwatch_client(builder)

    tables_report_email(
      to: 'test@example.com',
      bcc: 'bcc@example.com',
      subject: "Example #{mock_agency} Verification Demographics Report - #{Time.zone.now.to_date}",
      message: "Report: #{mock_agency} Verification Demographics Report - #{date.to_date}",
      attachment_format: :csv,
      reports: builder.as_emailable_reports,
    )
  end

  def monthly_sp_verification_report
    require 'reporting/sp_verification_report'

    date    = Time.zone.yesterday.end_of_day
    issuers = ['issuer1']
    agency  = 'Test_Agency'

    builder = Reporting::SpVerificationReport.new(
      time_range: date.all_month,
      issuers: issuers,
      agency_abbreviation: agency,
    )

    stub_cloudwatch_client(builder)

    tables_report_email(
      to: 'test@example.com',
      bcc: 'bcc@example.com',
      subject: "#{agency} Verification Report - #{date.to_date}",
      message: "Report: #{agency} Verification Report - #{date.to_date}",
      attachment_format: :csv,
      reports: builder.as_emailable_reports,
    )
  end

  def sp_monthly_credentials_report
    report_date = Time.zone.parse('2025-11-30').end_of_day
    config = {
      'issuers' => ['Issuer_2', 'Issuer_3', 'Issuer_4'],
      'agency_abbreviation' => 'PRTNR1',
      'partner_emails' => ['partner1@example.com'],
      'internal_emails' => ['internal1@example.com'],
    }
    report = Reports::SpCredMetricsReport.new(report_date, :internal)

    # Mock the partner lookup
    def report.partner_accounts
      [
        IaaReportingHelper::PartnerConfig.new(
          partner: 'Partner_1',
          issuers: ['Issuer_2', 'Issuer_3', 'Issuer_4'],
          start_date: 1.year.ago,
          end_date: 1.year.from_now,
        ),
      ]
    end

    report.instance_variable_set(:@report_date, report_date)
    report.instance_variable_set(:@report_receiver, :internal)
    report.instance_variable_set(:@issuers, config['issuers'])
    report.instance_variable_set(:@agency_abbreviation, config['agency_abbreviation'])
    report.instance_variable_set(:@partner_emails, config['partner_emails'])
    report.instance_variable_set(:@internal_emails, config['internal_emails'])
    report.instance_variable_set(
      :@report_name,
      "#{config['agency_abbreviation'].downcase}_monthly_cred_metrics",
    )

    fixture_csv_data = File.read(
      Rails.root.join('spec', 'fixtures', 'partner_cred_metrics_input.csv'),
    )

    report.define_singleton_method(:invoice_report_data) { fixture_csv_data }

    emailable_reports = report.as_emailable_partner_report(date: report_date)

    tables_report_email(
      to: 'test@example.com',
      subject: "Example Partner Monthly Credential Metrics - #{report_date.to_date}",
      message: report.preamble,
      reports: emailable_reports,
      attachment_format: :csv,
      nds: -> do
        {
          subject: "#{config['agency_abbreviation']} credential metrics · " \
            "#{report_date.strftime('%B %Y')}",
          message: report.nds_preamble,
        }
      end,
    )
  end

  def tables_report
    tables_report_email(
      to: 'test@example.com',
      subject: 'Example Report',
      message: 'Sample Message',
      attachment_format: :csv,
      reports: [
        Reporting::EmailableReport.new(
          table: [
            ['Some', 'String'],
            ['a', 'b'],
            ['c', 'd'],
          ],
        ),
        Reporting::EmailableReport.new(
          float_as_percent: true,
          table: [
            [nil, 'Int', 'Float as Percent'],
            ['Row 1', 1, 0.5],
            ['Row 2', 1, 1.5],
          ],
        ),
        Reporting::EmailableReport.new(
          float_as_percent: false,
          table: [
            [nil, 'Gigantic Int', 'Float as Float'],
            ['Row 1', 100_000_000, 1.0],
            ['Row 2', 123_456_789, 1.5],
          ],
        ),
      ],
    )
  end

  # These previews can be deleted after reports are decommissioned and their code is deleted
  def mfa_report_with_decommission_notice
    require 'reporting/cloudwatch_query_quoting'

    report = Reports::MfaReport.new
    report.report_date = Time.zone.yesterday

    tables_report_email(
      to: 'test@example.com',
      subject: 'Example MFA Report With Decommission Notice',
      message: report.message,
      attachment_format: :csv,
      reports: [
        Reporting::EmailableReport.new(table: [['Metric', 'Value'], ['Metric name 1', '1,000']]),
      ],
      nds: -> { { message: "Generated: #{Time.zone.today}", decommission_notice: true } },
    )
  end

  def authentication_report_with_decommission_notice
    require 'reporting/cloudwatch_query_quoting'

    report = Reports::AuthenticationReport.new
    report.report_date = Time.zone.yesterday

    tables_report_email(
      to: 'test@example.com',
      subject: 'Example Authentication Report With Decommission Notice',
      message: report.message,
      attachment_format: :csv,
      reports: [
        Reporting::EmailableReport.new(table: [['Metric', 'Value'], ['Metric name 1', '1,000']]),
      ],
      nds: -> { { message: "Generated: #{Time.zone.today}", decommission_notice: true } },
    )
  end

  def sp_issuer_user_counts_report_with_decommission_notice
    require 'reporting/cloudwatch_query_quoting'

    report = Reports::SpIssuerUserCountsReport.new

    tables_report_email(
      to: 'test@example.com',
      subject: 'Example SP Issuer User Counts Report With Decommission Notice',
      message: report.message,
      attachment_format: :csv,
      reports: [
        Reporting::EmailableReport.new(table: [['Metric', 'Value'], ['Metric name 1', '1,000']]),
      ],
      nds: -> { { message: "Generated: #{Time.zone.today}", decommission_notice: true } },
    )
  end

  def drop_off_report_with_decommission_notice
    require 'reporting/cloudwatch_query_quoting'

    report = Reports::DropOffReport.new

    tables_report_email(
      to: 'test@example.com',
      subject: 'Example Drop Off Report With Decommission Notice',
      message: report.preamble,
      attachment_format: :csv,
      reports: [
        Reporting::EmailableReport.new(table: [['Metric', 'Value'], ['Metric name 1', '1,000']]),
      ],
      nds: -> { { message: 'Drop Off Report', decommission_notice: true } },
    )
  end

  private

  # NDS::ReportMailerPreview overrides these
  def mailer
    ReportMailer
  end

  def tables_report_email(nds: nil, **args) # rubocop:disable Lint/UnusedMethodArgument
    mailer.tables_report(**args)
  end

  class FakeCloudwatchClient
    def initialize(data:)
      @data = data
    end

    def fetch(**)
      @data
    end
  end

  def stub_cloudwatch_client(report, data: [])
    class << report
      attr_accessor :_stubbed_cloudwatch_data

      def cloudwatch_client
        FakeCloudwatchClient.new(data: @_stubbed_cloudwatch_data)
      end
    end
    report._stubbed_cloudwatch_data = data
    report
  end
end
