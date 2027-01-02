# frozen_string_literal: true

module Encryption
  module Encryptors
    # Encrypts data under a high-entropy secret the person holds (a WebAuthn PRF output or a
    # per-user unlock key), then under the multi-region KMS key, the same two layers
    # PiiEncryptor uses for a password. The secret is already 256 bits of key material, so it goes
    # through HKDF (RFC 5869) instead of scrypt; KMS alone cannot open the result.
    class UnlockKeyEncryptor
      include ::NewRelic::Agent::MethodTracer

      VERSION = 1
      HKDF_SALT = 'login.gov unlock key encryptor'
      SECRET_BYTES = 32

      Ciphertext = RedactedStruct.new(:encrypted_data, :version, allowed_members: [:version]) do
        include Encodable
        class << self
          include Encodable
        end

        def self.parse_from_string(ciphertext_string)
          parsed_json = JSON.parse(ciphertext_string)
          encoded = parsed_json['encrypted_data']
          raise EncryptionError, 'ciphertext invalid' unless valid_base64_encoding?(encoded)
          new(decode(encoded), parsed_json['version'])
        rescue JSON::ParserError, TypeError
          raise EncryptionError, 'ciphertext is not valid JSON'
        end

        def to_s
          { encrypted_data: encode(encrypted_data), version: version }.to_json
        end
      end.freeze

      # @param secret [String] at least 32 bytes of key material
      # @param kms_context [String] names what is encrypted, so a ciphertext of one kind cannot be
      #   decrypted as another
      def initialize(secret, kms_context:)
        if secret.to_s.bytesize < SECRET_BYTES
          raise EncryptionError, 'unlock secret is too short'
        end
        @secret = secret
        @kms_context = kms_context
        @aes_cipher = AesCipherV2.new
        @multi_region_kms_client = KmsClient.new(
          kms_key_id: IdentityConfig.store.aws_kms_multi_region_key_id,
        )
      end

      def encrypt(plaintext, user_uuid:)
        aes_encrypted = aes_cipher.encrypt(plaintext, aes_key)
        kms_encrypted = multi_region_kms_client.encrypt(
          aes_encrypted, kms_encryption_context(user_uuid:)
        )
        Ciphertext.new(kms_encrypted, VERSION).to_s
      end

      # @raise [DecipherError] when the secret does not open the ciphertext
      def decrypt(ciphertext_string, user_uuid:)
        ciphertext = Ciphertext.parse_from_string(ciphertext_string)
        raise EncryptionError, 'unknown ciphertext version' if ciphertext.version != VERSION
        aes_encrypted = multi_region_kms_client.decrypt(
          ciphertext.encrypted_data, kms_encryption_context(user_uuid:)
        )
        aes_cipher.decrypt(aes_encrypted, aes_key)
      end

      private

      attr_reader :secret, :kms_context, :aes_cipher, :multi_region_kms_client

      # The KMS context is also the HKDF info, so each kind of ciphertext gets its own AES key.
      def aes_key
        @aes_key ||= OpenSSL::KDF.hkdf(
          secret,
          salt: HKDF_SALT,
          info: kms_context,
          length: 32,
          hash: 'SHA256',
        )
      end

      def kms_encryption_context(user_uuid:)
        { 'context' => kms_context, 'user_uuid' => user_uuid }
      end

      add_method_tracer :encrypt, "Custom/#{name}/encrypt"
      add_method_tracer :decrypt, "Custom/#{name}/decrypt"
    end
  end
end
