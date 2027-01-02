require 'rails_helper'
require 'test_account_command'

RSpec.describe TestAccountCommand do
  include TestAccountHelper

  let(:user) { create(:user) }
  let(:stdout) { StringIO.new }
  let(:analytics) { FakeAnalytics.new }
  let(:enroll_options) do
    %w[--identity payment_plan --owner agency.tester --by login.operator --days 30 --reason LG-1]
  end

  before do
    enable_test_accounts
    allow(Analytics).to receive(:new).and_return(analytics)
  end

  def run(*argv)
    described_class.new(argv:, stdout:).run
    stdout.string
  end

  it 'enrolls an account and records who did it' do
    expect(run('enroll', user.uuid, *enroll_options)).to include("Enrolled #{user.uuid}")

    expect(user.reload.test_account).to have_attributes(
      identity_key: 'payment_plan',
      owner: 'agency.tester',
      enrolled_by: 'login.operator',
      reason: 'LG-1',
    )
    expect(analytics).to have_logged_event(
      :test_account_enrolled,
      hash_including(
        identity_key: 'payment_plan',
        owner: 'agency.tester',
        enrolled_by: 'login.operator',
        reason: 'LG-1',
      ),
    )
  end

  it 'says why an account cannot be enrolled' do
    expect { run('enroll', 'nobody', *enroll_options) }
      .to raise_error(described_class::Error, /No account/)
    expect { run('enroll', user.uuid, '--identity', 'payment_plan') }
      .to raise_error(described_class::Error, 'Missing --owner, --by, --days, --reason')
    expect { run('enroll', create(:user, :proofed).uuid, *enroll_options) }
      .to raise_error(described_class::Error, /use a new account/)

    allow(IdentityConfig.store).to receive(:test_accounts_enabled).and_return(false)
    expect { run('enroll', user.uuid, *enroll_options) }
      .to raise_error(described_class::Error, 'Test accounts are off')
    expect(TestAccount.count).to eq(0)
  end

  it 'renews an account, but not for its owner or once revoked' do
    test_account = create(:test_account, user:, expires_at: 1.day.from_now)

    expect { run('renew', user.uuid, '--by', 'agency.tester', '--days', '9', '--reason', 'x') }
      .to raise_error(described_class::Error, /owner/)

    run('renew', user.uuid, '--by', 'login.operator', '--days', '9', '--reason', 'x')
    expect(test_account.reload.expires_at).to be_within(1.minute).of(9.days.from_now)
    expect(analytics).to have_logged_event(
      :test_account_renewed,
      hash_including(renewed_by: 'login.operator', reason: 'x'),
    )

    test_account.update!(revoked_at: Time.zone.now)
    expect { run('renew', user.uuid, '--by', 'login.operator', '--days', '9', '--reason', 'x') }
      .to raise_error(described_class::Error, /revoked/)
  end

  it 'revokes an account even with the feature off and the identity gone' do
    test_account = create(:test_account, user:)
    allow(IdentityConfig.store).to receive_messages(
      test_accounts_enabled: false,
      test_accounts_identities: {},
    )

    run('revoke', user.uuid, '--by', 'login.operator', '--reason', 'done')

    expect(test_account.reload.revoked_at).to be_present
    expect(analytics).to have_logged_event(
      :test_account_revoked,
      revoked_by: 'login.operator',
      reason: 'done',
    )
  end

  it 'lists accounts and identities' do
    create(:test_account, user:)

    expect(run('list')).to match(/#{user.uuid}\tpayment_plan\tagency.tester\tends /)
    expect(run('identities')).to include("payment_plan\nitin_payment_plan\n")
    expect(run).to include('test-account enroll')
  end
end
