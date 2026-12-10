require 'rails_helper'

RSpec.describe 'Account recovery replacement enrollment', type: :request do
  let(:user) { create(:user, :fully_registered) }
  let(:token) { SecureRandom.uuid }
  let!(:recovery_request) do
    create(
      :account_recovery_request,
      :granted,
      user: user,
      token_fingerprint: AccountRecovery::TokenCreator.fingerprint(token),
    )
  end

  before do
    get account_recovery_verify_path, params: { token: token }
    post account_recovery_verify_path,
         params: { request_id: recovery_request.id, user: { password: user.password } }
  end

  it 'cannot access the account or verify existing MFA during recovery' do
    [account_path, login_two_factor_authenticator_path,
     login_two_factor_webauthn_path, login_two_factor_backup_code_path].each do |path|
      get path

      expect(response).to redirect_to(account_recovery_new_mfa_setup_url)
    end
    expect(recovery_request.reload).to be_replacement_mfa_pending
  end

  it 'asks for confirmation before generating codes when no method was selected' do
    get backup_code_setup_path

    expect(response).to redirect_to(backup_code_confirm_setup_url)
    expect(user.backup_code_configurations).to be_empty
    expect(recovery_request.reload).to be_replacement_mfa_pending

    follow_redirect!
    expect(response).to have_http_status(:ok)
  end

  it 'keeps old MFA until the replacement codes are acknowledged' do
    post account_recovery_new_mfa_setup_path,
         params: { two_factor_options_form: { selection: ['backup_code'] } }
    follow_redirect!

    expect(response).to have_http_status(:ok)
    expect(recovery_request.reload).to be_replacement_mfa_pending
    expect(user.phone_configurations).not_to be_empty

    patch backup_code_continue_path,
          params: { backup_code_accepted_form: { backup_code_notice_accepted: '0' } }
    expect(recovery_request.reload).to be_replacement_mfa_pending

    patch backup_code_continue_path,
          params: { backup_code_accepted_form: { backup_code_notice_accepted: '1' } }

    expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::COMPLETED)
    expect(user.reload.phone_configurations).to be_empty
    expect(user.backup_code_configurations.count).to eq(BackupCodeGenerator::NUMBER_OF_CODES)
    get account_path
    expect(response).to have_http_status(:ok)
  end

  context 'when the replacement MFA window lapses' do
    let(:expired_message) do
      t(
        'account_recovery.new_mfa_setup.expired',
        interval: WaitPeriodFormatter.call(24.hours),
      )
    end

    before do
      allow(IdentityConfig.store).to receive(:account_recovery_replacement_mfa_window_hours)
        .and_return(24)
      get account_recovery_new_mfa_setup_path
      # Backdated rather than time-traveled so the browser session stays active.
      recovery_request.reload.update!(password_verified_at: 24.hours.ago)
    end

    it 'restores the old MFA and signs out instead of allowing MFA setup' do
      get phone_setup_path

      expect(response).to redirect_to(new_user_session_url)
      expect(flash[:error]).to eq(expired_message)
      expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::EXPIRED)
      expect(user.reload.phone_configurations.first).not_to be_suspended_for_account_recovery

      get account_path
      expect(response).to redirect_to(new_user_session_url)
    end

    it 'signs out a recovery session whose request the job already expired' do
      ExpireAccountRecoveryReplacementMfaJob.new.perform(Time.zone.now)

      get account_recovery_new_mfa_setup_path

      expect(response).to redirect_to(new_user_session_url)
      expect(flash[:error]).to eq(expired_message)
    end

    it 'requires the restored MFA when signing in with only the password' do
      get sign_out_path
      post new_user_session_path, params: { user: { email: user.email, password: user.password } }

      expect(response).to redirect_to(user_two_factor_authentication_url)
      expect(recovery_request.reload.state).to eq(AccountRecoveryRequest::EXPIRED)
    end
  end
end
