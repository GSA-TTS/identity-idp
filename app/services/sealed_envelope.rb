# frozen_string_literal: true

# Seals a JSON body to one P-256 public key and signs it, so that whoever carries it can neither
# read it nor change it. The America app and an agency's browser read and write the same format
# (`expo/src/notify/envelope.ts` and `notify/envelope.mjs` in slavingia/gsa).
#
#   context  lines of text that say what the envelope is for. Each end works it out for itself and
#            it is never sent, so an envelope can't be passed off as one for something else.
#   key      HKDF-SHA256 (RFC 5869) of the ECDH secret shared by the recipient's key and a key pair
#            made for this one envelope, with a random salt and the context as info
#   ct       the body as JSON under AES-256-GCM, with the context as the additional data and the
#            16-byte tag at the end
#   sig      ECDSA P-256 with SHA-256 over the context, epk, salt, iv and ct, one per line. It is
#            the 64 bytes r || s that a JWS uses (RFC 7518 §3.4), not DER.
#
# Every value is base64url without padding. Public keys are JWKs (RFC 7517) with only the members
# kty, crv, x and y.
#
# Nothing here opens an envelope, because Login.gov never holds a key that could.
class SealedEnvelope
  class InvalidKeyError < StandardError; end

  VERSION = 1
  CURVE = 'prime256v1'
  CIPHER = 'aes-256-gcm'
  MEMBERS = %w[v epk salt iv ct sig].freeze

  COORDINATE_BYTES = 32
  POINT_BYTES = 65
  SALT_BYTES = 16
  IV_BYTES = 12
  TAG_BYTES = 16
  SIGNATURE_BYTES = 64

  # What an agency, or Login.gov for it, seals to a person's device.
  # @return [String]
  def self.notice_context(agency:, recipient:, category:, template:, device:)
    context('login-notify/1', agency, recipient, category, template, device)
  end

  # What a person's device seals to an agency. It has its own label, so it can never be passed off
  # as a notice.
  # @return [String]
  def self.reply_context(agency:, recipient:, reply:, device:)
    context('login-notify/reply/1', agency, recipient, reply, device)
  end

  # Each part is a line, so a part with a line break in it could be read as two.
  def self.context(*parts)
    lines = parts.map(&:to_s)
    if lines.any? { |line| line.blank? || line.match?(/[\r\n]/) }
      raise ArgumentError, 'each part of a context is one line of text'
    end

    lines.join("\n")
  end
  private_class_method :context

  # @param [Hash] body anything that can be written as JSON
  # @param [Hash] recipient the public JWK that can open it
  # @param [OpenSSL::PKey::EC] signing_key the sender's P-256 private key
  # @param [String] context from notice_context or reply_context
  # @return [Hash{Symbol=>Object}]
  def self.seal(body, recipient:, signing_key:, context:)
    once = OpenSSL::PKey::EC.generate(CURVE)
    salt = SecureRandom.bytes(SALT_BYTES)
    secret = once.dh_compute_key(public_key(recipient).public_key)

    cipher = OpenSSL::Cipher.new(CIPHER).encrypt
    cipher.key = OpenSSL::KDF.hkdf(
      secret, salt:, info: context, length: cipher.key_len, hash: 'SHA256'
    )
    iv = cipher.random_iv
    cipher.auth_data = context
    ct = cipher.update(JSON.generate(body)) + cipher.final + cipher.auth_tag(TAG_BYTES)

    sealed = {
      v: VERSION,
      epk: encode(once.public_key.to_octet_string(:uncompressed)),
      salt: encode(salt),
      iv: encode(iv),
      ct: encode(ct),
    }
    sealed.merge(sig: encode(sign(signing_key, signed_text(sealed, context))))
  end

  # Whether this is a whole envelope, signed by this sender for this context. It says nothing about
  # what is inside.
  # @param [Hash] envelope
  # @param [Hash] sender the public JWK of the key that should have signed it
  # @return [Boolean]
  def self.authentic?(envelope, sender:, context:)
    return false unless well_formed?(envelope)

    envelope = envelope.to_h.symbolize_keys
    public_key(sender).verify(
      'SHA256', der_signature(decode(envelope[:sig])), signed_text(envelope, context)
    )
  rescue InvalidKeyError, OpenSSL::PKey::PKeyError
    false
  end

  # Whether it has every part, at the right size, and nothing else.
  # @return [Boolean]
  def self.well_formed?(envelope)
    return false unless envelope.respond_to?(:to_h)

    parts = envelope.to_h.stringify_keys
    return false unless parts.keys.sort == MEMBERS.sort && parts['v'] == VERSION

    epk, salt, iv, ct, sig = parts.values_at('epk', 'salt', 'iv', 'ct', 'sig').map { decode(_1) }
    epk&.bytesize == POINT_BYTES && epk.start_with?("\x04".b) && salt&.bytesize == SALT_BYTES &&
      iv&.bytesize == IV_BYTES && ct.present? && ct.bytesize > TAG_BYTES &&
      sig&.bytesize == SIGNATURE_BYTES
  end

  # Names an envelope in something that is signed elsewhere. Both ends can work it out from the
  # parts as they were sent, with no question about how the JSON around them was written.
  # @return [String] base64url SHA-256
  def self.digest(envelope)
    parts = envelope.to_h.symbolize_keys.values_at(:epk, :salt, :iv, :ct, :sig)
    Digest::SHA256.urlsafe_base64digest(parts.join("\n"))
  end

  # @param [Hash] jwk
  # @return [Hash{String=>String}] only the members that name a P-256 public key
  # @raise [InvalidKeyError]
  def self.public_jwk(jwk)
    public_key(jwk)
    jwk.to_h.stringify_keys.slice('kty', 'crv', 'x', 'y')
  end

  # @return [String] the RFC 7638 thumbprint, used as the key's `kid`
  # @raise [InvalidKeyError]
  def self.thumbprint(jwk)
    Digest::SHA256.urlsafe_base64digest(
      JSON.generate(public_jwk(jwk).slice('crv', 'kty', 'x', 'y').sort.to_h),
    )
  end

  # @return [OpenSSL::PKey::EC]
  # @raise [InvalidKeyError] when it isn't a point on the P-256 curve
  def self.public_key(jwk)
    parts = jwk.respond_to?(:to_h) ? jwk.to_h.stringify_keys : {}
    x, y = parts.values_at('x', 'y').map { decode(_1) }
    unless parts['kty'] == 'EC' && parts['crv'] == 'P-256' &&
           x&.bytesize == COORDINATE_BYTES && y&.bytesize == COORDINATE_BYTES
      raise InvalidKeyError, 'not a P-256 public key'
    end

    # OpenSSL::PKey::EC.new would go on to read a point that isn't on the curve as a curve's name.
    OpenSSL::PKey.read(subject_public_key_info("\x04".b + x + y))
  rescue OpenSSL::PKey::PKeyError
    raise InvalidKeyError, 'not a P-256 public key'
  end

  class << self
    private

    def signed_text(envelope, context)
      [context, *envelope.values_at(:epk, :salt, :iv, :ct)].join("\n")
    end

    def sign(key, text)
      OpenSSL::ASN1.decode(key.sign('SHA256', text)).value.map do |integer|
        integer.value.to_s(2).rjust(COORDINATE_BYTES, "\x00".b)
      end.join
    end

    def der_signature(raw)
      halves = [raw[0, COORDINATE_BYTES], raw[COORDINATE_BYTES, COORDINATE_BYTES]]
      OpenSSL::ASN1::Sequence(
        halves.map { |half| OpenSSL::ASN1::Integer(OpenSSL::BN.new(half, 2)) },
      ).to_der
    end

    # RFC 5480 §2
    def subject_public_key_info(point)
      OpenSSL::ASN1::Sequence(
        [
          OpenSSL::ASN1::Sequence(
            [OpenSSL::ASN1::ObjectId('id-ecPublicKey'), OpenSSL::ASN1::ObjectId(CURVE)],
          ),
          OpenSSL::ASN1::BitString(point),
        ],
      ).to_der
    end

    def encode(bytes)
      Base64.urlsafe_encode64(bytes, padding: false)
    end

    # @return [String, nil] nil when it isn't unpadded base64url
    def decode(text)
      return unless text.is_a?(String) && text.match?(/\A[A-Za-z0-9_-]+\z/)

      Base64.urlsafe_decode64(text)
    rescue ArgumentError
      nil
    end
  end
end
