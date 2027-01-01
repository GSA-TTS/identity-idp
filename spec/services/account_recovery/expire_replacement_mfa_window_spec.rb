require 'rails_helper'

RSpec.describe AccountRecovery::ExpireReplacementMfaWindow do
  let(:user) { create(:user, :fully_registered, :with_multiple_emails) }
  let(:recovery_request) { create(:account_recovery_request, :password_verified, user: user) }
  let(:now) { recovery_request.replacement_mfa_expires_at }

  subject(:result) { described_class.new(account_recovery_request: recovery_request).call(now:) }

  before do
    allow(IdentityConfig.store).to receive(:account_recovery_replacement_mfa_window_hours)
      .and_return(24)
    recovery_request.with_lock do
      AccountRecovery::SuspendExistingMfa.new(account_recovery_request: recovery_request).call
    end
  end

  it 'expires the request and restores the suspended MFA so the user can restart' do
    allow(IdentityConfig.store).to receive(:account_recovery_v2_enabled).and_return(true)
    expect(MfaPolicy.new(user.reload).two_factor_enabled?).to eq(false)

    expect(result).to eq(true)

    expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::EXPIRED)
    expect(recovery_request.failure_reason).to eq('replacement_mfa_not_added')
    expect(user.reload.phone_configurations.where.not(account_recovery_request_id: nil))
      .to be_empty
    expect(MfaPolicy.new(user).two_factor_enabled?).to eq(true)
    expect(AccountRecovery::EligibilityPolicy.new(user:).eligible?).to eq(true)
  end

  it 'emails every confirmed address' do
    emails = user.confirmed_email_addresses.map(&:email)
    expect(emails.count).to be > 1

    expect { result }.to change { ActionMailer::Base.deliveries.count }.by(emails.count)
    expect(ActionMailer::Base.deliveries.last(emails.count).flat_map(&:to))
      .to match_array(emails)
  end

  it 'leaves a request whose window has not lapsed' do
    service = described_class.new(account_recovery_request: recovery_request)

    expect { expect(service.call(now: now - 1.second)).to eq(false) }
      .not_to change { ActionMailer::Base.deliveries.count }
    expect(recovery_request.reload).to be_replacement_mfa_pending
  end

  it 'rolls back MFA restoration when the expiry transition fails' do
    allow(recovery_request).to receive(:update!)
      .and_raise(ActiveRecord::RecordInvalid.new(recovery_request))

    expect { expect { result }.to raise_error(ActiveRecord::RecordInvalid) }
      .not_to change { ActionMailer::Base.deliveries.count }
    expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::REPLACEMENT_MFA_PENDING)
    expect(user.phone_configurations.where(account_recovery_request_id: recovery_request.id))
      .not_to be_empty
  end

  it 'does not expire or restore MFA for a request completed after loading it' do
    AccountRecoveryRequest.find(recovery_request.id)
      .update!(state: AccountRecoveryRequest::COMPLETED, completed_at: Time.zone.now)

    expect { expect(result).to eq(false) }
      .not_to change { ActionMailer::Base.deliveries.count }
    expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::COMPLETED)
    expect(user.phone_configurations.where(account_recovery_request_id: recovery_request.id))
      .not_to be_empty
  end
end
