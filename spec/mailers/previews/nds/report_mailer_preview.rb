module NDS
  # The previews in ReportMailerPreview, with the NDS versions of the emails
  class ReportMailerPreview < ::ReportMailerPreview
    # Rails only lists the previews that a class defines itself
    def self.emails
      superclass.emails
    end

    private

    def mailer
      ReportMailer
    end

    def tables_report_email(nds: -> { {} }, **args)
      mailer.tables_report(**args, **nds.call)
    end
  end
end
