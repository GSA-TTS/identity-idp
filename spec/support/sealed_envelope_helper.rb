# frozen_string_literal: true

# The ends of a sealed envelope that Login.gov never is: an agency or a phone that holds a private
# key. Written from the format alone, without the constants of SealedEnvelope.
module SealedEnvelopeHelper
  def new_sealing_key
    OpenSSL::PKey::EC.generate('prime256v1')
  end

  # @return [Hash] the public half, as a phone or a browser would send it
  def public_jwk_for(key)
    JWT::JWK.new(key).export.slice(:kty, :crv, :x, :y)
  end

  # @return [Object] what was sealed
  # @raise [OpenSSL::Cipher::CipherError] when the key or the context is another one
  def open_sealed_envelope(envelope, private_key:, context:)
    envelope = envelope.to_h.symbolize_keys
    epk, salt, iv, sealed = envelope.values_at(:epk, :salt, :iv, :ct)
      .map { |part| Base64.urlsafe_decode64(part) }

    group = OpenSSL::PKey::EC::Group.new('prime256v1')
    point = OpenSSL::PKey::EC::Point.new(group, OpenSSL::BN.new(epk, 2))
    secret = private_key.dh_compute_key(point)

    cipher = OpenSSL::Cipher.new('aes-256-gcm').decrypt
    cipher.key = OpenSSL::KDF.hkdf(secret, salt:, info: context, length: 32, hash: 'SHA256')
    cipher.iv = iv
    cipher.auth_tag = sealed[-16..]
    cipher.auth_data = context
    JSON.parse(cipher.update(sealed[0...-16]) + cipher.final)
  end
end

RSpec.configure { |config| config.include SealedEnvelopeHelper }
