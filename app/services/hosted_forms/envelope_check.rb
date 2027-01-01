# frozen_string_literal: true

module HostedForms
  # Checks what someone sealed before Login.gov holds it: one whole envelope for each key it should
  # be sealed to, no bigger than allowed, signed by who it should be for this and nothing else.
  # What is inside can't be checked here.
  class EnvelopeCheck
    attr_reader :envelopes

    # @param [Hash] envelopes by the key each one is sealed to
    # @param [Array<String>] recipients the keys there should be one for
    # @param [Hash] sender public JWK
    # @param [String] context
    def initialize(envelopes, recipients:, sender:, context:)
      @envelopes = envelopes
      @recipients = recipients
      @sender = sender
      @context = context
    end

    # @return [Symbol, nil]
    def error
      return :invalid_envelope if !whole?
      return :keys_changed if envelopes.keys.sort != recipients.sort
      return :invalid_signature if !signed?

      nil
    end

    def too_large?
      return false if !envelopes.is_a?(Hash)

      envelopes.values.any? { |envelope| envelope.to_json.bytesize > self.class.max_bytes }
    end

    def byte_size
      envelopes.to_json.bytesize
    end

    def self.max_bytes
      IdentityConfig.store.hosted_forms_max_envelope_bytes
    end

    private

    attr_reader :recipients, :sender, :context

    def whole?
      envelopes.is_a?(Hash) && envelopes.present? &&
        envelopes.values.all? { |envelope| SealedEnvelope.well_formed?(envelope) }
    end

    def signed?
      envelopes.values.all? do |envelope|
        SealedEnvelope.authentic?(envelope, sender:, context:)
      end
    end
  end
end
