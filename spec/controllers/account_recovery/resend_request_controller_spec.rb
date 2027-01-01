require 'rails_helper'

RSpec.describe AccountRecovery::ResendRequestController do
  let(:user) { create(:user, :fully_registered) }
  let(:recovery_request) { create(:account_recovery_request, :waiting, user: user) }

  describe '#create' do
    it 'resends the request notice and returns to the confirmation page' do
      delivery = instance_double(ActionMailer::MessageDelivery)
      allow(UserMailer).to receive(:with).with(
        user: user,
        email_address: user.last_sign_in_email_address,
      ).and_return(double(account_recovery_request: delivery))
      allow(delivery).to receive(:deliver_now_or_later)

      post :create, params: {
        account_recovery: {
          signed_id: AccountRecovery::ResendRequestNotice.signed_id_for(recovery_request),
        },
      }

      expect(response).to redirect_to(account_recovery_confirm_request_url)
      expect(flash[:success]).to eq(t('account_recovery.confirm_request.resend_success'))
      expect(flash[:email]).to eq(user.last_sign_in_email_address.email)
    end

    it 'rejects invalid signed request IDs without sending email' do
      expect(UserMailer).not_to receive(:with)

      post :create, params: { account_recovery: { signed_id: 'invalid' } }

      expect(response).to redirect_to(root_url)
      expect(flash[:error]).to eq(t('account_recovery.confirm_request.resend_error'))
    end
  end
end
