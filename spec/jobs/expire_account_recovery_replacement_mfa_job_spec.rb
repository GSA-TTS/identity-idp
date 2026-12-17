require 'rails_helper'

RSpec.describe ExpireAccountRecoveryReplacementMfaJob do
  let(:user) { create(:user, :fully_registered) }
  let(:now) { Time.zone.now }

  before do
    allow(IdentityConfig.store).to receive(:account_recovery_replacement_mfa_window_hours)
      .and_return(24)
  end

  describe '#perform' do
    it 'expires a request whose replacement MFA window lapsed and emails the user' do
      recovery_request = create(
        :account_recovery_request,
        :replacement_mfa_pending,
        user: user,
        password_verified_at: now - 24.hours,
      )

      expect { expect(described_class.new.perform(now)).to eq(1) }
        .to change { ActionMailer::Base.deliveries.count }.by(1)
      expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::EXPIRED)
      expect(recovery_request.failure_reason).to eq('replacement_mfa_not_added')
    end

    it 'leaves a request still within its replacement MFA window' do
      recovery_request = create(
        :account_recovery_request,
        :replacement_mfa_pending,
        user: user,
        password_verified_at: now - 23.hours,
      )

      expect(described_class.new.perform(now)).to eq(0)
      expect(recovery_request.reload).to be_replacement_mfa_pending
    end

    it 'leaves requests that have not reached password verification' do
      recovery_request = create(
        :account_recovery_request,
        :granted,
        user: user,
        token_expires_at: now - 1.hour,
      )

      expect(described_class.new.perform(now)).to eq(0)
      expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::GRANTED)
    end

    it 'logs the number of expired requests' do
      stub_analytics
      job = described_class.new
      allow(job).to receive(:analytics).and_return(@analytics)
      create(
        :account_recovery_request,
        :replacement_mfa_pending,
        user: user,
        password_verified_at: now - 25.hours,
      )

      job.perform(now)

      expect(@analytics).to have_logged_event(
        :account_recovery_job_mark_replacement_mfa_expired,
        count: 1,
      )
    end
  end
end
