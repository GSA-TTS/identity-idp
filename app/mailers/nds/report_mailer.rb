# frozen_string_literal: true

module NDS
  # NDS versions of the emails in ReportMailer. ReportMailer.enabled_version chooses between them.
  class ReportMailer < ::ReportMailer
    skip_before_action :attach_images, only: [:warn_error]

    layout 'nds/mailer', only: [:deleted_user_accounts_report, :tables_report]

    # Reserve space for inlined styles and the email shell. Attachments always use all rows.
    SUMMARY_CELL_LIMIT = 90

    def warn_error(email:, error:, env: Rails.env)
      @error = error
      description = if error.is_a?(ServiceProviderSeeder::ExtraServiceProviderError)
                      "#{APP_NAME}: Service providers missing from configuration"
                    else
                      "identity-idp error: #{error.class.name}"
                    end
      mail(to: email, subject: "[#{env}] #{description}")
    end

    # @param [String] email
    # @param [String] subject
    # @param [String] env name of current deploy environment
    # @param [String, String[]] message Message(s) to use as email prelude
    # @param [Boolean] decommission_notice Show the partner portal transition notice
    # @param [Integer, nil] summary_table_count Show only totals from the first N tables
    # @param [:csv,:xlsx] attachment_format
    # @param [Array<EmailableReport>] reports
    #   an array of tables (which are arrays of rows (arrays of strings))
    #   each table can have a first "row" that is a hash with options
    def tables_report(
      to:,
      subject:, reports:, attachment_format:, bcc: nil,
      cc: nil,
      message: nil,
      summary_table_count: nil,
      summary_description: nil,
      decommission_notice: false,
      env: Identity::Hostdata.env || 'local'
    )
      @header = subject
      @message = message
      @summary_description = summary_description
      @decommission_notice = decommission_notice

      @reports = reports.map(&:dup).each_with_index do |report, index|
        report.title ||= report.subtitle || "Table #{index + 1}"
      end

      case attachment_format
      when :csv
        @attachment_label = @reports.one? ? 'a CSV file' : 'CSV files'
        @reports.each do |report|
          filename = "#{report.filename || report.title.parameterize}.csv"

          attachments[filename] = CSV.generate do |csv|
            report.table.each do |row|
              csv << row
            end
          end
        end
      when :xlsx
        @attachment_label = 'an Excel workbook'
        Axlsx::Package.new do |package|
          @reports.each do |report|
            name = report.title.byteslice(0...31)

            package.workbook.add_worksheet(name: name) do |sheet|
              report.table.each do |row|
                sheet.add_row(row)
              end
            end
          end

          attachments['report.xlsx'] = package.to_stream.read
        end
      else
        raise ArgumentError, "unknown attachment_format=#{attachment_format}"
      end

      cell_count = @reports.sum { |report| report.table.sum(&:size) }
      @summary = summary_table_count.present? || cell_count > SUMMARY_CELL_LIMIT
      summarize_reports(summary_table_count || @reports.size) if @summary
      mail(to: to, bcc: bcc, cc: cc, subject: "[#{env}] #{subject}")
    end

    private

    def summarize_reports(count)
      remaining = SUMMARY_CELL_LIMIT
      @reports = @reports.first(count).filter_map do |report|
        sample = report.table.first(2)
        cells = sample.sum(&:size)
        next if cells > remaining

        remaining -= cells
        report.table = sample
        report
      end
    end

    def logo_path
      'app/assets/images/email/nds-logo.png'
    end
  end
end
