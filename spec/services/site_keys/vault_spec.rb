require 'rails_helper'

RSpec.describe SiteKeys::Vault do
  let(:user) { create(:user) }
  let(:user_session) { {} }
  let(:password) { user.password }
  let(:analytics) { FakeAnalytics.new }

  subject(:vault) { described_class.new(user:, user_session:, analytics:) }

  def fresh_vault
    described_class.new(user: User.find(user.id), user_session: {})
  end

  def rewrap(vault, new_password)
    vault.store_rewrapped!(
      vault.wrap_cached_key(new_password), expected_fingerprint: vault.stored_fingerprint
    )
  end

  describe '#unlock' do
    context 'when the user has no site key' do
      it 'does not create one unless asked to' do
        expect(vault.unlock(password)).to be_nil
        expect(user.reload.site_key).to be_nil
      end

      it 'creates and caches a 32-byte key when asked to' do
        private_key = vault.unlock(password, create: true)

        expect(private_key.bytesize).to eq(32)
        expect(vault.unlocked?).to eq(true)
        expect(analytics).to have_logged_event(:site_key_created)
      end

      it 'does not keep the plaintext key in the session' do
        private_key = vault.unlock(password, create: true)

        expect(user_session.values.join).not_to include(Base64.strict_encode64(private_key))
      end
    end

    context 'when the user has a site key' do
      let!(:created) { create_site_key(user) }

      it 'returns the same private key in a new session' do
        expect(vault.unlock(password)).to eq(created.private_key)
      end

      it 'raises a mismatch error for the wrong password' do
        expect { vault.unlock('wrong password!!') }.to raise_error(SiteKeys::MismatchError)
      end

      it 'does not create a second key' do
        expect(vault.unlock(password, create: true)).to eq(created.private_key)
        expect(SiteKey.where(user:).count).to eq(1)
      end

      it 'raises an encryption error instead of stranding a row with a missing wrap' do
        allow(user).to receive(:site_key).and_return(
          build(:site_key, user:, encrypted_private_key: nil),
        )

        expect { vault.unlock(password, create: true) }
          .to raise_error(Encryption::EncryptionError, 'site key wrap is missing')
      end
    end
  end

  describe '#replace!' do
    let!(:created) { create_site_key(user, password: 'some other password') }

    it 'drops the stale wrap and makes a new key for a listed client' do
      expect(vault.replace!(password, create: true)).to eq(:replaced)

      expect(vault.private_key.bytesize).to eq(32)
      expect(vault.private_key).not_to eq(created.private_key)
      expect(analytics).to have_logged_event(:site_key_created)
      expect(SiteKey.where(user:).count).to eq(1)
      expect(user.reload.site_key.id).not_to eq(created.record.id)
      expect(vault.unlocked?).to eq(true)
    end

    it 'drops the stale wrap and makes nothing for another client' do
      expect(vault.replace!(password, create: false)).to eq(:removed)
      expect(SiteKey.where(user:).count).to eq(0)
      expect(vault.unlocked?).to eq(false)
    end

    it 'opens a key another session rewrapped since instead of replacing it' do
      other = fresh_vault
      other.unlock('some other password')
      rewrap(other, password)

      expect(vault.replace!(password, create: true)).to eq(:reopened)
      expect(vault.private_key).to eq(created.private_key)
      expect(user.reload.site_key.id).to eq(created.record.id)
      expect(analytics).to_not have_logged_event(:site_key_created)
    end

    it 'opens a key another session inserted at the same moment' do
      other = fresh_vault
      other.unlock('some other password')
      rewrap(other, password)
      # The row is not there yet when this session looks, so its insert hits the unique index.
      allow(SiteKey).to receive(:lock).and_return(SiteKey.none)

      expect(vault.replace!(password, create: true)).to eq(:reopened)
      expect(vault.private_key).to eq(created.private_key)
      expect(SiteKey.where(user:).count).to eq(1)
    end

    it 'makes nothing for another client when another session deleted the key' do
      SiteKey.where(user:).delete_all

      expect(vault.replace!(password, create: false)).to eq(:removed)
      expect(SiteKey.where(user:).count).to eq(0)
    end

    it 'keeps the existing row when wrapping the replacement key fails transiently' do
      allow(Encryption::KmsClient).to receive(:new).and_wrap_original do |original, **kwargs|
        client = original.call(**kwargs)
        allow(client).to receive(:encrypt).and_raise(Encryption::EncryptionError, 'kms down')
        client
      end

      expect { vault.replace!(password, create: true) }
        .to raise_error(Encryption::EncryptionError, 'kms down')
      expect(user.reload.site_key).to eq(created.record)
    end

    it 'rolls back the delete when creating the replacement row fails' do
      allow(SiteKey).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, 'db error')

      expect { vault.replace!(password, create: true) }
        .to raise_error(ActiveRecord::StatementInvalid, 'db error')
      expect(user.reload.site_key).to eq(created.record)
    end
  end

  describe '#wrap_cached_key and #store_rewrapped!' do
    let!(:created) { create_site_key(user) }

    it 'rewraps the unlocked key under a new password' do
      vault.unlock(password)
      rewrap(vault, 'a brand new password')

      expect(fresh_vault.unlock('a brand new password')).to eq(created.private_key)
    end

    it 'returns nil while the key is locked' do
      expect(vault.wrap_cached_key('a brand new password')).to be_nil
    end

    it 'raises and leaves alone a key another session rewrapped since' do
      expected_fingerprint = vault.stored_fingerprint
      vault.unlock(password)
      other = fresh_vault
      other.unlock(password)
      rewrap(other, 'other session password')

      expect do
        vault.store_rewrapped!(
          vault.wrap_cached_key('a brand new password'), expected_fingerprint:
        )
      end.to raise_error(SiteKeys::ConcurrentChangeError)

      expect(fresh_vault.unlock('other session password')).to eq(created.private_key)
    end

    it 'does nothing when another session deleted the key' do
      vault.unlock(password)
      wrap = vault.wrap_cached_key('a brand new password')
      SiteKey.where(user:).delete_all

      expect { vault.store_rewrapped!(wrap, expected_fingerprint: vault.stored_fingerprint) }
        .not_to raise_error
      expect { vault.store_rewrapped!(nil, expected_fingerprint: nil) }.not_to raise_error
    end
  end

  describe '#unlocked?' do
    before { create_site_key(user) }

    it 'is false once another session changes the stored wrap' do
      vault.unlock(password)
      other = fresh_vault
      other.unlock(password)
      rewrap(other, 'a brand new password')
      user.reload

      expect(vault.unlocked?).to eq(false)
    end
  end

  describe '#locked?' do
    it 'is true while the key is locked' do
      create_site_key(user)

      expect(vault.locked?).to eq(true)
    end

    it 'is false once the key is unlocked' do
      create_site_key(user)
      vault.unlock(password)

      expect(vault.locked?).to eq(false)
    end

    it 'is false for a user without a key' do
      expect(vault.locked?).to eq(false)
    end
  end

  describe '#cache_unlocked' do
    it 'keeps a key opened another way, such as with a passkey' do
      private_key = vault.unlock(password, create: true)
      other_session = {}
      other_vault = described_class.new(user: User.find(user.id), user_session: other_session)
      other_vault.mark_unavailable

      other_vault.cache_unlocked(private_key)

      expect(other_vault.status).to eq(:ready)
      expect(other_vault.private_key).to eq(private_key)
      expect(other_session.values.join).not_to include(Base64.strict_encode64(private_key))
    end
  end

  describe '#private_key' do
    let!(:created) { create_site_key(user) }

    it 'returns the 32-byte key while the key is unlocked' do
      vault.unlock(password)

      expect(vault.private_key).to eq(created.private_key)
    end

    it 'is nil in a session that has not entered the password' do
      expect(vault.private_key).to be_nil
    end

    it 'is nil and records analytics when KMS decryption fails transiently' do
      analytics = instance_double(Analytics)
      vault_with_analytics = described_class.new(user:, user_session:, analytics:)
      vault_with_analytics.unlock(password)
      allow_any_instance_of(SessionEncryptor).to receive(:kms_decrypt)
        .and_raise(Encryption::EncryptionError, 'kms down')
      expect(analytics).to receive(:site_key_unlock_failed)
        .with(error: 'kms down', replaced: false)

      expect(vault_with_analytics.private_key).to be_nil
    end

    it 'is nil and records analytics when cached payload is invalid Base64' do
      analytics = instance_double(Analytics)
      vault_with_analytics = described_class.new(user:, user_session:, analytics:)
      vault_with_analytics.unlock(password)
      allow_any_instance_of(SessionEncryptor).to receive(:kms_decrypt).and_return('not!base64!')
      expect(analytics).to receive(:site_key_unlock_failed)
        .with(error: /invalid base64/, replaced: false)

      expect(vault_with_analytics.private_key).to be_nil
    end
  end
end
