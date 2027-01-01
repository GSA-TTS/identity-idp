# frozen_string_literal: true

require 'optparse'

# Enrolls, renews, revokes and lists test accounts. Run with bin/test-account.
class TestAccountCommand
  class Error < StandardError; end

  BANNER = <<~STR
    Test accounts for production. See docs/test-accounts.md.

      test-account identities
      test-account list
      test-account enroll UUID --identity KEY --owner USERNAME --by USERNAME --days N --reason REASON
      test-account renew UUID --by USERNAME --days N --reason REASON
      test-account revoke UUID --by USERNAME --reason REASON

  STR

  def initialize(argv:, stdout:)
    @argv = argv.dup
    @stdout = stdout
    @options = {}
  end

  def run
    parser.parse!(argv)
    subcommand, uuid = argv

    case subcommand
    when 'identities' then stdout.puts(TestIdentity.usable_keys)
    when 'list' then list
    when 'enroll' then enroll(uuid)
    when 'renew' then renew(uuid)
    when 'revoke' then revoke(uuid)
    else stdout.puts(parser)
    end
  rescue ActiveRecord::RecordInvalid => err
    raise Error, err.record.errors.full_messages.to_sentence
  end

  private

  attr_reader :argv, :stdout, :options

  def list
    TestAccount.includes(:user).order(:expires_at).each do |test_account|
      stdout.puts(
        [
          test_account.user&.uuid || '(deleted)',
          test_account.identity_key,
          test_account.owner,
          status(test_account),
        ].join("\t"),
      )
    end
  end

  def status(test_account)
    return 'revoked' if test_account.revoked_at
    return 'expired' unless test_account.expires_at.future?
    "ends #{test_account.expires_at.to_date.iso8601}"
  end

  def enroll(uuid)
    raise Error, 'Test accounts are off' unless TestAccount.enabled?
    require_options(:identity, :owner, :by, :days, :reason)
    user = find_user(uuid)

    user.with_lock do
      TestAccount.create!(
        user:,
        identity_key: options[:identity],
        owner: options[:owner],
        enrolled_by: options[:by],
        reason: options[:reason],
        expires_at:,
      )
    end

    analytics(user.reload).test_account_enrolled(
      identity_key: options[:identity],
      owner: options[:owner],
      enrolled_by: options[:by],
      reason: options[:reason],
      expires_at: expires_at.iso8601,
    )
    stdout.puts("Enrolled #{uuid} until #{expires_at.to_date.iso8601}")
  end

  def renew(uuid)
    raise Error, 'Test accounts are off' unless TestAccount.enabled?
    require_options(:by, :days, :reason)
    test_account = find_test_account(uuid)
    raise Error, 'A revoked test account can’t be renewed' if test_account.revoked_at
    raise Error, 'The owner can’t renew their own' if test_account.owner.casecmp?(options[:by])

    test_account.update!(expires_at:)
    analytics(test_account.user).test_account_renewed(
      renewed_by: options[:by],
      reason: options[:reason],
      expires_at: expires_at.iso8601,
    )
    stdout.puts("Renewed #{uuid} until #{expires_at.to_date.iso8601}")
  end

  # Works with the feature off, and when the identity has gone from configuration.
  def revoke(uuid)
    require_options(:by, :reason)
    test_account = find_test_account(uuid)
    raise Error, 'Already revoked' if test_account.revoked_at

    test_account.revoked_at = Time.zone.now
    test_account.save!(validate: false)
    analytics(test_account.user).test_account_revoked(
      revoked_by: options[:by],
      reason: options[:reason],
    )
    stdout.puts("Revoked #{uuid}")
  end

  def find_user(uuid)
    User.find_by(uuid:) || raise(Error, 'No account with that UUID')
  end

  def find_test_account(uuid)
    find_user(uuid).test_account || raise(Error, 'That is not a test account')
  end

  def expires_at
    @expires_at ||= options[:days].days.from_now
  end

  def require_options(*names)
    missing = names.select { |name| options[name].blank? }
    return if missing.empty?
    raise Error, "Missing #{missing.map { |name| "--#{name}" }.join(', ')}"
  end

  def analytics(user)
    Analytics.new(user:, request: nil, session: {}, sp: nil)
  end

  def parser
    @parser ||= OptionParser.new do |opts|
      opts.banner = BANNER
      opts.on('--identity KEY', 'Which made-up person to give the account') do |value|
        options[:identity] = value
      end
      opts.on('--owner USERNAME', 'Who is responsible for the account') do |value|
        options[:owner] = value
      end
      opts.on('--by USERNAME', 'Who is running this. Not the owner') do |value|
        options[:by] = value
      end
      opts.on('--days N', Integer, 'Days until it ends') { |value| options[:days] = value }
      opts.on('--reason REASON', 'Ticket or reason') { |value| options[:reason] = value }
    end
  end
end
