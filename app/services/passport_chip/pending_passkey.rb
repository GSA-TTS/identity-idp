# frozen_string_literal: true

# rubocop:disable Style/MutableConstant
module PassportChip
  # A passkey the native app made and the server verified, waiting for the
  # person to confirm it from their signed-in browser. Until then it is not a
  # way to sign in: the link that started the app is not proof of who holds it.
  PendingPasskey = RedactedStruct.new(
    :id, :credential_id, :credential_public_key, :transports, :authenticator_data_flags,
    :aaguid, :name,
    keyword_init: true,
    allowed_members: [:id, :transports, :authenticator_data_flags, :aaguid, :name]
  ) do
    def self.redis_key_prefix
      'dcs:chip-passkey'
    end

    def self.keep(pending)
      EncryptedRedisStructStorage.store(
        pending,
        expires_in: IdentityConfig.store.doc_capture_request_valid_for_minutes.minutes.in_seconds,
      )
    end

    def self.for(uuid)
      EncryptedRedisStructStorage.load(uuid, type: self)
    end

    def self.discard(uuid)
      REDIS_POOL.with do |client|
        client.del(EncryptedRedisStructStorage.key(uuid, type: self))
      end
    end

    # @return [Boolean] Whether the account has the passkey now
    def add_to(user, default_name:)
      user.webauthn_configurations.create(
        credential_public_key:,
        credential_id:,
        name: unique_name(user, name.presence || default_name),
        platform_authenticator: true,
        transports:,
        authenticator_data_flags:,
        aaguid:,
      ).persisted?
    end

    private

    def unique_name(user, name)
      taken = user.webauthn_configurations.where('name LIKE ?', "#{name}%").count
      taken.zero? ? name : "#{name} (#{taken})"
    end
  end
end
# rubocop:enable Style/MutableConstant
