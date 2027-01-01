require 'rails_helper'

RSpec.describe PasswordCaptureController do
  include PasskeyHelper

  describe '#update' do
    let(:user) { create(:user, :fully_registered, password: 'a really long sekrit') }

    context 'form returns success' do
      let(:pii) { { first_name: 'Jane', ssn: '111-11-1111' } }

      before do
        allow(controller).to receive(:cache_user_proofing_events).and_return(double)
      end

      it 'decrypts PII and redirects' do
        create(:profile, :active, :verified, user: user, pii: pii)

        stub_sign_in(user)

        expect(controller.user_session[:encrypted_profiles]).to be nil
        expect(controller).to_not have_received(:cache_user_proofing_events)

        params = { password: 'a really long sekrit' }
        get :new
        patch :create, params: { user: params }

        expect(response).to redirect_to account_path
        expect(controller.user_session[:encrypted_profiles]).to_not be nil
        expect(controller).to have_received(:cache_user_proofing_events)
      end
    end

    context 'with a locked site key' do
      before do
        create_site_key(user)
        stub_sign_in(user)
      end

      it 'unlocks the key' do
        get :new
        patch :create, params: { user: { password: 'a really long sekrit' } }

        expect(SiteKeys::Vault.new(user:, user_session: controller.user_session).unlocked?)
          .to eq(true)
        expect(controller.user_session).to_not have_key(:site_key_unlock_attempted)
      end

      it 'clears an earlier failed attempt once the key opens' do
        controller.user_session[:site_key_unlock_attempted] = true

        patch :create, params: { user: { password: 'a really long sekrit' } }

        expect(controller.user_session).to_not have_key(:site_key_unlock_attempted)
      end

      it 'records the attempt when the key stays locked' do
        allow_any_instance_of(SiteKeys::Cipher).to receive(:unwrap)
          .and_raise(Encryption::EncryptionError, 'malformed wrap')

        patch :create, params: { user: { password: 'a really long sekrit' } }

        expect(controller.user_session[:site_key_unlock_attempted]).to eq(true)
      end

      it 'does not record an attempt when the password is wrong' do
        get :new
        patch :create, params: { user: { password: 'a wrong password' } }

        expect(controller.user_session).to_not have_key(:site_key_unlock_attempted)
      end
    end

    context 'form errors' do
      it 'increases password attempts' do
        stub_sign_in(user)

        params = { password: 'a wrong password' }
        get :new
        patch :create, params: { user: params }

        expect(controller.session[:password_attempts]).to eq 1
        expect(response).to redirect_to capture_password_path
      end
    end
  end

  context 'with an account that has no password' do
    let(:user) { create(:user, email: nil, password: nil) }
    let!(:passkey) { create_passkey(user:) }
    let(:prf_output) { Base64.strict_encode64(SecureRandom.random_bytes(32)) }
    let(:params) { passkey.assertion.merge(prf_output:) }

    before do
      allow(FeatureManagement).to receive(:passkey_unlock_enabled?).and_return(true)
      allow(WebauthnVerificationForm).to receive(:domain_name)
        .and_return(PasskeyHelper::PASSKEY_DOMAIN_NAME)
      user.update!(accepted_terms_at: Time.zone.now)
      stub_sign_in(user)
    end

    it 'asks for nothing when nothing was verified' do
      get :new

      expect(response).to redirect_to account_path
    end

    context 'when what was verified is encrypted with a passkey' do
      let!(:profile) do
        vault = UnlockKeys::Vault.new(user:, user_session: {})
        vault.unlock_with_passkey(passkey.webauthn_configuration, prf_output, create: true)
        create(:profile, :active, :verified, user:).tap do |profile|
          profile.encrypt_pii_with_unlock_key(
            Pii::Attributes.new_from_hash(Idp::Constants::MOCK_IDV_APPLICANT), vault
          )
          profile.save!
        end
      end

      before { controller.user_session[:webauthn_challenge] = passkey_challenge }

      def opened
        Pii::Cacher.new(user, controller.user_session).fetch(profile.id)
      end

      it 'asks for the passkey that opens it, and not for one that does not' do
        create(:webauthn_configuration, :platform_authenticator, user:)
        get :new

        expect(response).to render_template(:passkey)
        expect(assigns(:passkey_credentials).pluck(:id))
          .to eq([passkey.webauthn_configuration.credential_id])
        expect(controller.user_session[:webauthn_challenge]).to_not eq(passkey_challenge)
      end

      it 'opens it, and goes on to where the person was going' do
        controller.user_session[:stored_location] = manage_password_url
        post :create, params: params

        expect(response).to redirect_to manage_password_url
        expect(opened.first_name).to eq(Idp::Constants::MOCK_IDV_APPLICANT[:first_name])
      end

      it 'opens nothing without what the passkey gives, and asks again' do
        post :create, params: params.except(:prf_output)

        expect(response).to redirect_to capture_password_url
        expect(flash[:error]).to eq(t('passkey_unlock.open.error'))
        expect(opened).to be_nil
      end

      it 'opens nothing when the phone did not check who was holding it' do
        post :create, params: passkey.assertion(user_verified: false).merge(prf_output:)

        expect(response).to redirect_to capture_password_url
        expect(opened).to be_nil
      end
    end
  end
end
