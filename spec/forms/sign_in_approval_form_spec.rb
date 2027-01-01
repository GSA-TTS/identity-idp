require 'rails_helper'

RSpec.describe SignInApprovalForm do
  let(:user) { create(:user) }
  let(:passkey) { FakePasskey.new(user:) }
  let(:approval_request) do
    create(:sign_in_approval_request, user:, shown_number: '123456', issuer: 'urn:test')
  end
  let(:assertion) { passkey.assertion(challenge: approval_request.webauthn_challenge) }
  let(:number) { '123456' }

  subject(:result) do
    SignInApprovalForm.new(
      user:,
      approval_request:,
      number:,
      protocol: 'http://',
      **assertion,
    ).submit
  end

  def expect_refused(error_details, wrong_number_count: 0)
    expect(result.success?).to eq(false)
    expect(result.to_h[:error_details]).to eq(error_details)
    expect(approval_request.reload.status).to_not eq('approved')
    expect(approval_request.wrong_number_count).to eq(wrong_number_count)
  end

  it 'approves with the number and a passkey' do
    expect(result.to_h).to eq(
      success: true,
      issuer: 'urn:test',
      wrong_number_count: 0,
      webauthn_configuration_id: passkey.configuration.id,
      frontend_error: nil,
      webauthn_aaguid: passkey.configuration.aaguid,
      webauthn_transports: passkey.configuration.transports,
      authenticator_data_flags: { up: true, uv: true, be: false, bs: false, at: false, ed: false },
    )
    expect(approval_request.reload.status).to eq('approved')
    expect(user.reload.second_factor_attempts_count).to eq(0)
  end

  context 'with a wrong number' do
    let(:number) { '654321' }

    it 'counts it against the request and the account' do
      expect_refused({ number: { wrong_number: true } }, wrong_number_count: 1)
      expect(user.reload.second_factor_attempts_count).to eq(1)
    end

    it 'locks the account when it is the last try the account has' do
      user.update!(
        second_factor_attempts_count: IdentityConfig.store.login_otp_confirmation_max_attempts - 1,
      )

      expect(result.success?).to eq(false)
      expect(user.reload).to be_locked_out
    end
  end

  [nil, '', ['123456'], { '0' => '123456' }].each do |odd_number|
    context "when the number is #{odd_number.inspect}" do
      let(:number) { odd_number }

      it 'is a wrong number' do
        expect_refused({ number: { wrong_number: true } }, wrong_number_count: 1)
      end
    end
  end

  context 'when the account is locked' do
    before { user.update!(second_factor_locked_at: Time.zone.now) }

    it 'refuses, without checking the number' do
      expect_refused({ user: { locked_out: true } })
    end
  end

  context 'when the request ended' do
    before do
      assertion
      approval_request.deny!
    end

    it 'refuses' do
      expect_refused({ approval_request: { not_pending: true } })
    end
  end

  context 'when the request ends after the form is made' do
    it 'refuses' do
      allow(approval_request).to receive(:pending?).and_wrap_original do |original|
        original.call.tap { SignInApprovalRequest.find(approval_request.id).cancel! }
      end

      expect_refused({ approval_request: { not_pending: true } })
    end
  end

  describe 'the passkey' do
    let(:number) { '654321' }

    it 'has to sign this request' do
      other_request = create(:sign_in_approval_request)
      assertion.replace(passkey.assertion(challenge: other_request.webauthn_challenge))

      expect_refused({ passkey: { invalid: true } })
    end

    it 'has to be unlocked with a face, a fingerprint or a passcode' do
      assertion.replace(
        passkey.assertion(challenge: approval_request.webauthn_challenge, user_verified: false),
      )

      expect_refused({ passkey: { invalid: true } })
    end

    it 'has to belong to the person' do
      assertion.replace(
        FakePasskey.new(user: create(:user))
          .assertion(challenge: approval_request.webauthn_challenge),
      )

      expect_refused({ passkey: { invalid: true } })
    end

    it 'has to be present' do
      assertion.transform_values! { nil }

      expect_refused({ passkey: { invalid: true } })
    end

    context 'when it is a security key' do
      let(:passkey) { FakePasskey.new(user:, platform_authenticator: false) }

      it 'is refused' do
        expect_refused({ passkey: { invalid: true } })
      end
    end
  end
end
