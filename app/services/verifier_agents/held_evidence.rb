# frozen_string_literal: true

module VerifierAgents
  # What a verified document said, kept encrypted in Redis from the evidence
  # step until the person adds their Social Security number, and no longer than
  # the verification is open. It is never written to the database or a log.
  # rubocop:disable Style/MutableConstant
  HeldEvidence = RedactedStruct.new(:id, :pii, keyword_init: true) do
    def self.redis_key_prefix
      'verifier_agent:evidence'
    end

    def self.store(verification, pii)
      EncryptedRedisStructStorage.store(
        new(id: verification.uuid, pii:),
        expires_in: [(verification.expires_at - Time.zone.now).to_i, 1].max,
      )
    end

    def self.load(verification)
      EncryptedRedisStructStorage.load(verification.uuid, type: self)&.pii&.deep_symbolize_keys
    end

    def self.discard(verification)
      REDIS_POOL.with do |client|
        client.del(EncryptedRedisStructStorage.key(verification.uuid, type: self))
      end
    end
  end
  # rubocop:enable Style/MutableConstant
end
