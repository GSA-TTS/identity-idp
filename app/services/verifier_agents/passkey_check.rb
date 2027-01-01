# frozen_string_literal: true

module VerifierAgents
  # A fresh passkey assertion by the agent, with user verification, over a
  # challenge issued for one verification. It is asked for at every
  # attestation, however recently the agent signed in, so that the attestation
  # is made by the agent in person and not by someone holding an unlocked phone.
  class PasskeyCheck
    SESSION_KEY = :verifier_agent_attestation_challenge
    VALID_FOR = 5.minutes.freeze

    def self.issue(session:, verification:, user:, web_origin:)
      challenge = SecureRandom.random_bytes(32)
      session[SESSION_KEY] = {
        'verification' => verification.uuid,
        'challenge' => Base64.strict_encode64(challenge),
        'issued_at' => Time.zone.now.to_i,
      }
      {
        challenge: Base64.urlsafe_encode64(challenge, padding: false),
        rp_id: URI.parse(web_origin).host,
        allow_credentials: user.webauthn_configurations.map do |configuration|
          {
            id: Base64.urlsafe_encode64(
              Base64.decode64(configuration.credential_id),
              padding: false,
            ),
            transports: configuration.transports,
          }.compact
        end,
        user_verification: 'required',
        timeout: 60_000,
      }
    end

    def initialize(session:, verification:, user:, webauthn:, web_origin:)
      @web_origin = web_origin
      @issued = session.delete(SESSION_KEY)
      @verification = verification
      @user = user
      @webauthn = webauthn.respond_to?(:to_unsafe_h) ? webauthn.to_unsafe_h : webauthn.to_h
      @webauthn = @webauthn.with_indifferent_access
    end

    # @return [Symbol, nil] Why the passkey was refused
    def failure
      return :passkey_failed if !challenge_current?
      return :passkey_failed if configuration.nil?
      return :user_verification_required if !user_verified?
      return :passkey_failed if !assertion.valid?(
        challenge,
        expected_origins.origins,
        public_key: Base64.decode64(configuration.credential_public_key),
        sign_count: 0,
        user_verification: true,
        **expected_origins.verification_options,
      )
      nil
    rescue ArgumentError, OpenSSL::PKey::PKeyError, IOError, WebAuthn::Error
      :passkey_failed
    end

    def configuration
      return @configuration if defined?(@configuration)
      raw = decode(webauthn[:credential_id])
      @configuration = raw && user.webauthn_configurations.find_by(
        credential_id: [Base64.strict_encode64(raw), webauthn[:credential_id].to_s],
      )
    end

    private

    attr_reader :issued, :verification, :user, :webauthn, :web_origin

    def challenge_current?
      issued.is_a?(Hash) &&
        issued['verification'] == verification.uuid &&
        issued['issued_at'].to_i >= VALID_FOR.ago.to_i
    end

    def challenge
      Base64.strict_decode64(issued['challenge'].to_s)
    end

    def user_verified?
      WebAuthn::AuthenticatorData.deserialize(decode(webauthn[:authenticator_data]).to_s).user_verified?
    rescue StandardError
      false
    end

    def assertion
      WebAuthn::AuthenticatorAssertionResponse.new(
        authenticator_data: decode(webauthn[:authenticator_data]).to_s,
        client_data_json: decode(webauthn[:client_data_json]).to_s,
        signature: decode(webauthn[:signature]).to_s,
      )
    end

    def expected_origins
      @expected_origins ||= WebauthnExpectedOrigins.new(web_origin)
    end

    # The app may send standard or URL-safe base64.
    def decode(value)
      return nil if !value.is_a?(String) || value.empty?
      Base64.urlsafe_decode64(value.tr('+/', '-_').delete('='))
    rescue ArgumentError
      nil
    end
  end
end
