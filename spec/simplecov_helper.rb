require 'simplecov/no_defaults'
require 'simplecov/formatter/html_formatter'
require 'simplecov-cobertura'

class SimplecovHelper
  def self.start
    configure
    SimpleCov.start

    at_exit do
      SimpleCov.run_exit_tasks!
    end
  end

  def self.configure
    SimpleCov.configure do |config|
      if ENV['CI_JOB_NAME']
        # this puts results in different sub-folders of coverage/ for each parallel test worker
        #  by using the job name. Folders end up being coverage/specs-1-5, coverage/specs-2-5, etc.
        #  This is not necessarily folder name friendly, so non-alphabetic/numeric characters are
        #  removed.
        job_name = ENV['CI_JOB_NAME'].downcase
          .gsub(/[^a-z0-9]/, '-')[0..62]
          .gsub(/(\A-+|-+\z)/, '')
        config.command_name job_name
        config.coverage_dir "coverage/#{job_name}"
      end

      config.enable_coverage :branch

      config.formatter SimpleCov::Formatter::MultiFormatter.new(configured_formatters)

      config.cover '{app,lib}/**/*.rb'
      config.group 'Controllers', 'app/controllers'
      config.group 'Forms', 'app/forms'
      config.group 'Models', 'app/models'
      config.group 'Mailers', 'app/mailers'
      config.group 'Helpers', 'app/helpers'
      config.group 'Jobs', %w[app/jobs app/workers]
      config.group 'Libraries', 'lib/'
      config.group 'Presenters', 'app/presenters'
      config.group 'Services', 'app/services'
      config.skip %r{^/spec/}
      config.skip '/vendor/bundle/'
      config.skip '/config/'
      config.skip '/lib/deploy/migration_statement_timeout.rb'
      config.skip '/lib/tasks/create_test_accounts.rb'
      config.skip %r{^/db/}
      config.skip %r{^/\.gem/}
      config.skip %r{/vendor/ruby/}
    end
  end

  def self.configured_formatters
    formatters = [
      SimpleCov::Formatter::SimpleFormatter,
      SimpleCov::Formatter::HTMLFormatter,
    ]
    if ENV['GITLAB_CI']
      # GitLab CI uses Cobertura formatter to display diffs in pull requests
      formatters << SimpleCov::Formatter::CoberturaFormatter
    end

    formatters
  end
end
