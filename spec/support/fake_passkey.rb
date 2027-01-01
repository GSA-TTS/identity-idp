require 'webauthn/fake_client'

# A passkey on a person's phone. It makes real keys and signatures, so the server checks them for
# real.
class FakePasskey
  attr_reader :configuration

  def initialize(user:, platform_authenticator: true)
    @client = WebAuthn::FakeClient.new(
      "http://#{IdentityConfig.store.domain_name}",
      encoding: :base64,
    )
    response = client.create['response']
    credential = WebAuthn::AuthenticatorAttestationResponse.new(
      attestation_object: Base64.strict_decode64(response['attestationObject']),
      client_data_json: Base64.strict_decode64(response['clientDataJSON']),
    ).credential
    @configuration = FactoryBot.create(
      :webauthn_configuration,
      user:,
      platform_authenticator:,
      credential_id: Base64.strict_encode64(credential.id),
      credential_public_key: Base64.strict_encode64(credential.public_key),
    )
  end

  # What the phone sends after the person unlocks it to sign the challenge
  # @param challenge [String] in base64url
  def assertion(challenge:, user_verified: true)
    result = client.get(
      challenge: Base64.strict_encode64(Base64.urlsafe_decode64(challenge)),
      user_verified:,
    )
    {
      credential_id: result['rawId'],
      authenticator_data: result['response']['authenticatorData'],
      client_data_json: result['response']['clientDataJSON'],
      signature: result['response']['signature'],
    }
  end

  private

  attr_reader :client
end
