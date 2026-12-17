require 'rails_helper'

RSpec.describe AccountRecovery::ResendRequestNotice do
  let(:user) { create(:user, :fully_registered) }
  let(:recovery_request) { create(:account_recovery_request, :waiting, user: user) }
  let(:signed_id) { described_class.signed_id_for(recovery_request) }
  subject(:result) { described_class.new(signed_id: signed_id).call }

  describe '#call' do
    it 'resends the request notice to the sign-in email without changing recovery state' do
      delivery = instance_double(ActionMailer::MessageDelivery)
      allow(UserMailer).to receive(:with).with(
        user: user,
        email_address: user.last_sign_in_email_address,
      ).and_return(double(account_recovery_request: delivery))
      expect(delivery).to receive(:deliver_now_or_later)

      expect(result).to be_success
      expect(result.account_recovery_request).to eq(recovery_request)
      expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::WAITING)
    end

    it 'does not resend an invalid signed request' do
      service = described_class.new(signed_id: 'invalid')

      expect(UserMailer).not_to receive(:with)
      result = service.call

      expect(result).not_to be_success
      expect(result.account_recovery_request).to be_nil
    end

    it 'does not resend a request after it leaves the waiting state' do
      recovery_request.update!(state: AccountRecoveryRequest::GRANTED)

      expect(UserMailer).not_to receive(:with)
      expect(result).not_to be_success
      expect(result.failure_reason).to eq(described_class::NOT_WAITING)
    end

    it 'rate limits repeated resends' do
      RateLimiter.new(
        user: user,
        rate_limit_type: :account_recovery_request,
      ).increment_to_limited!

      expect(UserMailer).not_to receive(:with)
      expect(result).not_to be_success
      expect(result.failure_reason).to eq(described_class::RATE_LIMITED)
    end
  end
end
