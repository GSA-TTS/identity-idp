require 'rails_helper'

RSpec.describe UnlockKeys::Vault do
  include SiteKeyHelper

  let(:user) { create(:user, :proofed) }
  let(:password) { user.password }
  let(:passkey) { create(:webauthn_configuration, :platform_authenticator, user:) }
  let(:prf_output) { Base64.strict_encode64(SecureRandom.random_bytes(32)) }
  let(:analytics) { FakeAnalytics.new }

  before do
    allow(FeatureManagement).to receive(:passkey_unlock_enabled?).and_return(true)
  end

  def vault_for(session, target_user: User.find(user.id))
    described_class.new(user: target_user, user_session: session, analytics:)
  end

  # Signs in with the password, as Users::SessionsController and PasswordCaptureController do.
  def sign_in_with_password(session, with_password: password)
    target_user = User.find(user.id)
    Pii::Cacher.new(target_user, session).save(with_password, target_user.active_profile)
    vault_for(session, target_user:).unlock_with_password(with_password)
  end

  def active_profile
    Profile.find(user.active_profile.id)
  end

  def decrypted_pii(session)
    Pii::Cacher.new(user, session).fetch(user.active_profile.id)
  end

  describe '.prf_salt' do
    it 'is a fixed 32-byte value while the feature is enabled' do
      expect(Base64.strict_decode64(described_class.prf_salt).bytesize).to eq(32)
    end

    it 'is nil while the feature is disabled, so the browser is not asked for the extension' do
      allow(FeatureManagement).to receive(:passkey_unlock_enabled?).and_return(false)

      expect(described_class.prf_salt).to be_nil
    end
  end

  describe '#unlock_with_password' do
    it 'creates an unlock key and a passkey-openable copy of the profile' do
      sign_in_with_password({})

      expect(user.reload.unlock_key.encrypted_key_password).to be_present
      expect(active_profile.encrypted_pii_unlock_key_multi_region).to be_present
    end

    it 'does not create an unlock key for a user with nothing to protect' do
      unverified = create(:user, :fully_registered)
      described_class.new(user: unverified, user_session: {})
        .unlock_with_password(unverified.password)

      expect(unverified.reload.unlock_key).to be_nil
    end

    it 'keeps the unlock key out of the session in plaintext' do
      session = {}
      sign_in_with_password(session)

      expect(session[described_class::SESSION_KEY]).to be_present
      key = Base64.strict_decode64(
        SessionEncryptor.new.kms_decrypt(session[described_class::SESSION_KEY]),
      )
      expect(session.to_json).not_to include(Base64.strict_encode64(key))
    end

    it 'opens an existing unlock key without replacing it' do
      sign_in_with_password({})
      key_check = user.reload.unlock_key.key_check

      session = {}
      sign_in_with_password(session)

      expect(user.reload.unlock_key.key_check).to eq(key_check)
      expect(vault_for(session).unlocked?).to eq(true)
    end
  end

  describe '#unlock_with_passkey' do
    context 'when the browser returns no PRF result' do
      it 'leaves the profile locked and logs that the passkey is unsupported' do
        sign_in_with_password({})
        session = {}

        expect(vault_for(session).unlock_with_passkey(passkey, nil)).to eq(:unsupported)
        expect(decrypted_pii(session)).to be_nil
        expect(analytics).to have_logged_event(:passkey_unlock_attempted, outcome: 'unsupported')
      end
    end

    context 'when the PRF result is not 32 bytes' do
      it 'is treated as unsupported' do
        expect(vault_for({}).unlock_with_passkey(passkey, Base64.strict_encode64('short')))
          .to eq(:unsupported)
        expect(vault_for({}).unlock_with_passkey(passkey, 'not base64!')).to eq(:unsupported)
      end
    end

    context 'when the passkey is used while the password has unlocked the profile' do
      it 'wraps the unlock key so the passkey alone opens the profile next time' do
        session = {}
        sign_in_with_password(session)
        expect(vault_for(session).unlock_with_passkey(passkey, prf_output)).to eq(:wrapped)

        new_session = {}
        expect(vault_for(new_session).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
        expect(decrypted_pii(new_session).first_name).to eq(
          Idp::Constants::MOCK_IDV_APPLICANT[:first_name],
        )
        expect(analytics).to have_logged_event(:passkey_unlock_attempted, outcome: 'unlocked')
      end

      it 'does not store the PRF result' do
        session = {}
        sign_in_with_password(session)
        vault_for(session).unlock_with_passkey(passkey, prf_output)

        expect(WebauthnUnlockWrap.last.encrypted_key).not_to include(prf_output)
        expect(session.to_json).not_to include(prf_output)
      end
    end

    context 'when the passkey is used before the password' do
      it 'waits for the password, then wraps the unlock key for the passkey' do
        sign_in_with_password({})

        session = {}
        expect(vault_for(session).unlock_with_passkey(passkey, prf_output)).to eq(:pending)
        expect(session.to_json).not_to include(prf_output)
        sign_in_with_password(session)

        expect(vault_for({}).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
      end
    end

    context 'when the passkey is used before another one that opens the key' do
      let(:new_passkey) { create(:webauthn_configuration, :platform_authenticator, user:) }
      let(:new_prf_output) { Base64.strict_encode64(SecureRandom.random_bytes(32)) }

      before do
        session = {}
        sign_in_with_password(session)
        vault_for(session).unlock_with_passkey(passkey, prf_output)
      end

      it 'waits for the other passkey, then opens the profile alone next time' do
        session = {}
        expect(vault_for(session).unlock_with_passkey(new_passkey, new_prf_output)).to eq(:pending)
        expect(vault_for(session).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
        expect(session).not_to have_key(described_class::PENDING_SESSION_KEY)

        next_session = {}
        expect(vault_for(next_session).unlock_with_passkey(new_passkey, new_prf_output))
          .to eq(:unlocked)
        expect(decrypted_pii(next_session)).to be_present
      end

      it 'keeps a working wrap when the same passkey first gave a different PRF result' do
        session = {}
        expect(vault_for(session).unlock_with_passkey(passkey, new_prf_output)).to eq(:pending)
        expect(vault_for(session).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)

        expect(vault_for({}).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
      end
    end

    context 'with a different PRF result than the one the passkey was wrapped with' do
      it 'does not open the profile' do
        session = {}
        sign_in_with_password(session)
        vault_for(session).unlock_with_passkey(passkey, prf_output)

        other_output = Base64.strict_encode64(SecureRandom.random_bytes(32))
        new_session = {}
        expect(vault_for(new_session).unlock_with_passkey(passkey, other_output)).to eq(:pending)
        expect(decrypted_pii(new_session)).to be_nil
      end
    end

    context 'with another passkey of the same user' do
      it 'does not open the profile with a wrap made for a different passkey' do
        session = {}
        sign_in_with_password(session)
        vault_for(session).unlock_with_passkey(passkey, prf_output)
        other_passkey = create(:webauthn_configuration, :platform_authenticator, user:)

        new_session = {}
        expect(vault_for(new_session).unlock_with_passkey(other_passkey, prf_output))
          .to eq(:pending)
        expect(decrypted_pii(new_session)).to be_nil
      end
    end

    it 'does not open anything once the passkey is deleted' do
      session = {}
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)

      expect { passkey.destroy! }.to change { WebauthnUnlockWrap.count }.by(-1)
    end

    it 'opens nothing when only KMS is available' do
      session = {}
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)

      wrap = WebauthnUnlockWrap.last
      expect do
        Encryption::Encryptors::UnlockKeyEncryptor.new(
          SecureRandom.random_bytes(32), kms_context: described_class::PRF_KMS_CONTEXT
        ).decrypt(wrap.encrypted_key, user_uuid: user.uuid)
      end.to raise_error(Encryption::DecipherError)
    end
  end

  context 'with an account that has no password and is about to save what was verified' do
    let(:user) { create(:user, email: nil, password: nil) }
    let(:pii) { Pii::Attributes.new_from_hash(Idp::Constants::MOCK_IDV_APPLICANT) }

    def unlock(session, with: passkey, prf: prf_output, create: true)
      vault_for(session).unlock_with_passkey(with, prf, create:)
    end

    it 'creates a key that the passkey opens, with nothing to open yet' do
      session = {}
      expect(unlock(session)).to eq(:wrapped)
      encrypted = vault_for(session).encrypt_pii(pii)
      expect(encrypted).not_to include('FAKEY')
      create(:profile, :active, user:).update!(
        encrypted_pii_multi_region: nil, encrypted_pii_unlock_key_multi_region: encrypted,
      )

      new_session = {}
      expect(unlock(new_session, create: false)).to eq(:unlocked)
      expect(decrypted_pii(new_session)).to eq(pii)
      expect(user.reload.unlock_key.encrypted_key_password).to be_nil
    end

    it 'creates no key unless asked to' do
      expect(unlock({}, create: false)).to eq(:pending)
      expect(user.reload.unlock_key).to be_nil
    end

    it 'creates no key for a passkey that cannot open one' do
      expect(unlock({}, prf: nil)).to eq(:unsupported)
      expect(user.reload.unlock_key).to be_nil
    end

    it 'keeps a key that another passkey opens' do
      unlock({})
      other_passkey = create(:webauthn_configuration, :platform_authenticator, user:)

      expect { expect(unlock({}, with: other_passkey)).to eq(:pending) }
        .to_not change { user.reload.unlock_key.key_check }
    end

    it 'replaces a key that no passkey opens any more' do
      unlock({})
      lost = user.reload.unlock_key.key_check
      passkey.destroy!
      other_passkey = create(:webauthn_configuration, :platform_authenticator, user:)

      expect(unlock({}, with: other_passkey)).to eq(:wrapped)
      expect(user.reload.unlock_key.key_check).to_not eq(lost)
    end

    it 'encrypts nothing while the key is locked' do
      unlock({})

      expect { vault_for({}).encrypt_pii(pii) }.to raise_error(Encryption::EncryptionError)
    end
  end

  describe 'site keys' do
    before do
      allow(IdentityConfig.store).to receive(:site_key_allowed_issuers).and_return(['issuer'])
    end

    it 'opens the site key with the passkey alone' do
      created = create_site_key(user)
      session = {}
      SiteKeys::Vault.new(user: User.find(user.id), user_session: session).unlock(password)
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)
      expect(user.site_key.reload.encrypted_private_key_unlock_key).to be_present

      new_session = {}
      vault_for(new_session).unlock_with_passkey(passkey, prf_output)
      site_key_vault = SiteKeys::Vault.new(user: User.find(user.id), user_session: new_session)

      expect(site_key_vault.status).to eq(:ready)
      expect(site_key_vault.private_key).to eq(created.private_key)
    end

    it 'opens a site key for a user who has not verified their identity' do
      unverified = create(:user, :fully_registered)
      created = create_site_key(unverified)
      session = {}
      SiteKeys::Vault.new(user: unverified, user_session: session).unlock(unverified.password)
      vault = described_class.new(user: User.find(unverified.id), user_session: session)
      vault.unlock_with_password(unverified.password)
      vault.unlock_with_passkey(passkey_for(unverified), prf_output)

      new_session = {}
      described_class.new(user: User.find(unverified.id), user_session: new_session)
        .unlock_with_passkey(unverified.webauthn_configurations.last, prf_output)

      expect(SiteKeys::Vault.new(user: unverified, user_session: new_session).private_key)
        .to eq(created.private_key)
    end

    def passkey_for(target_user)
      create(:webauthn_configuration, :platform_authenticator, user: target_user)
    end
  end

  describe 'changing the password' do
    it 'keeps the passkey working and rewraps the unlock key under the new password' do
      session = {}
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)

      new_password = 'a new and different password'
      vault = vault_for(session)
      wrap = vault.wrap_for_password(new_password)
      User.find(user.id).update!(password: new_password)
      vault.store_password_wrap!(wrap)

      expect(vault_for({}).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
      new_session = {}
      vault_for(new_session).unlock_with_password(new_password)
      expect(vault_for(new_session).unlocked?).to eq(true)
    end

    it 'does not store a wrap made for an unlock key another session replaced' do
      session = {}
      sign_in_with_password(session)
      vault = vault_for(session)
      wrap = vault.wrap_for_password('a new and different password')
      UnlockKey.forget_for!(user)
      sign_in_with_password({})
      replaced = user.reload.unlock_key.encrypted_key_password

      vault.store_password_wrap!(wrap)

      expect(user.reload.unlock_key.encrypted_key_password).to eq(replaced)
    end

    it 'rewraps a key a passkey opened under a password changed in another session' do
      session = {}
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)
      new_password = 'a new and different password'
      User.find(user.id).update!(password: new_password)
      active_profile.tap do |profile|
        profile.encrypt_pii(decrypted_pii(session), new_password)
        profile.save!
      end

      new_session = {}
      expect(vault_for(new_session).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
      vault_for(new_session).unlock_with_password(new_password)

      expect(vault_for({}).tap { |v| v.unlock_with_password(new_password) }.unlocked?).to eq(true)
      expect(user.reload.unlock_key.webauthn_unlock_wraps.count).to eq(1)
    end
  end

  describe 'when the profile is re-encrypted' do
    it 'drops the stale copy and writes a new one from the session' do
      session = {}
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)

      profile = active_profile
      profile.encrypt_pii(decrypted_pii(session), password)
      profile.save!
      expect(active_profile.encrypted_pii_unlock_key_multi_region).to be_nil

      vault_for(session).sync!
      expect(active_profile.encrypted_pii_unlock_key_multi_region).to be_present
    end

    it 'opens nothing while any profile is missing its copy' do
      session = {}
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)
      active_profile.update!(encrypted_pii_unlock_key_multi_region: nil)

      new_session = {}
      expect(vault_for(new_session).unlock_with_passkey(passkey, prf_output)).to eq(:unlocked)
      expect(Pii::Cacher.new(user, new_session).exists_in_session?).to eq(false)
    end
  end

  describe 'UnlockKey.forget_for!' do
    it 'removes the unlock key, its passkey wraps and every copy it encrypted' do
      create_site_key(user)
      session = {}
      SiteKeys::Vault.new(user: User.find(user.id), user_session: session).unlock(password)
      sign_in_with_password(session)
      vault_for(session).unlock_with_passkey(passkey, prf_output)

      UnlockKey.forget_for!(user)

      expect(UnlockKey.where(user_id: user.id)).to be_empty
      expect(WebauthnUnlockWrap.count).to eq(0)
      expect(active_profile.encrypted_pii_unlock_key_multi_region).to be_nil
      expect(SiteKey.find_by(user_id: user.id).encrypted_private_key_unlock_key).to be_nil
      expect(vault_for({}).unlock_with_passkey(passkey, prf_output)).to eq(:pending)
    end
  end

  it 'is removed with the account' do
    session = {}
    sign_in_with_password(session)
    vault_for(session).unlock_with_passkey(passkey, prf_output)

    User.find(user.id).destroy!

    expect(UnlockKey.count).to eq(0)
    expect(WebauthnUnlockWrap.count).to eq(0)
  end
end
