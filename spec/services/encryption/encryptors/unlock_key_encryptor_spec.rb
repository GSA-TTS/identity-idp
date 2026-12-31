require 'rails_helper'

RSpec.describe Encryption::Encryptors::UnlockKeyEncryptor do
  let(:secret) { SecureRandom.random_bytes(32) }
  let(:user_uuid) { SecureRandom.uuid }
  let(:kms_context) { 'unlock-key-webauthn-prf' }
  let(:plaintext) { 'the unlock key' }

  subject(:encryptor) { described_class.new(secret, kms_context:) }

  it 'round-trips under the same secret, context and user' do
    ciphertext = encryptor.encrypt(plaintext, user_uuid:)

    expect(ciphertext).not_to include(plaintext)
    expect(encryptor.decrypt(ciphertext, user_uuid:)).to eq(plaintext)
  end

  it 'encrypts under the multi-region KMS key with the context and user' do
    kms_client = instance_double(Encryption::KmsClient, encrypt: 'kms ciphertext')
    expect(Encryption::KmsClient).to receive(:new)
      .with(kms_key_id: IdentityConfig.store.aws_kms_multi_region_key_id)
      .and_return(kms_client)

    encryptor.encrypt(plaintext, user_uuid:)

    expect(kms_client).to have_received(:encrypt)
      .with(anything, { 'context' => kms_context, 'user_uuid' => user_uuid })
  end

  it 'does not decrypt under a different secret' do
    ciphertext = encryptor.encrypt(plaintext, user_uuid:)

    expect do
      described_class.new(SecureRandom.random_bytes(32), kms_context:)
        .decrypt(ciphertext, user_uuid:)
    end.to raise_error(Encryption::DecipherError)
  end

  it 'does not decrypt under a different context, even with the same secret' do
    ciphertext = encryptor.encrypt(plaintext, user_uuid:)

    expect do
      described_class.new(secret, kms_context: 'pii-unlock-key').decrypt(ciphertext, user_uuid:)
    end.to raise_error(Encryption::EncryptionError)
  end

  it 'does not decrypt for a different user' do
    ciphertext = encryptor.encrypt(plaintext, user_uuid:)

    expect { encryptor.decrypt(ciphertext, user_uuid: SecureRandom.uuid) }
      .to raise_error(Encryption::EncryptionError)
  end

  it 'rejects a secret shorter than 256 bits' do
    expect { described_class.new('short', kms_context:) }
      .to raise_error(Encryption::EncryptionError, /too short/)
  end

  it 'rejects malformed ciphertext' do
    expect { encryptor.decrypt('not json', user_uuid:) }.to raise_error(Encryption::EncryptionError)
    expect { encryptor.decrypt({ encrypted_data: '!!' }.to_json, user_uuid:) }
      .to raise_error(Encryption::EncryptionError)
  end

  it 'does not reveal the ciphertext when inspected' do
    ciphertext = described_class::Ciphertext.new('secret bytes', 1)

    expect(ciphertext.inspect).not_to include('secret bytes')
  end
end
