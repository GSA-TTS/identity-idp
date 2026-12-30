# frozen_string_literal: true

module DigitalId
  # Takes a wallet's answer in one of the wire formats, decrypts it with the
  # key kept for the request, rebuilds the session transcript the wallet must
  # have signed, and hands both to the mdoc verifier.
  class Presentation
    APPLE_ALGORITHM = 'APPLE-HPKE-v1'

    # @param [DigitalId::Request] request The request this answers, as kept on the server
    # @param [Array<String>] origins The origins the answer may have been given to
    def initialize(request:, origins:, trusted_issuers: Config.trusted_issuers, now: Time.zone.now)
      @request = request
      @origins = origins
      @trusted_issuers = trusted_issuers
      @now = now
    end

    # @param [String] format apple_identity_document, org_iso_mdoc or openid4vp_dc_api
    # @param [String, Hash] response What the platform returned
    # @return [DigitalId::MdocVerifier::Result]
    def verify(format:, response:)
      device_response, transcripts = send(Config::FORMATS.fetch(format.to_s), response)
      MdocVerifier.new(
        device_response:, session_transcripts: transcripts, trusted_issuers:, now:,
      ).call
    rescue KeyError
      failure(:format)
    rescue Error => error
      failure(error.code)
    rescue CBOR::MalformedFormatError, EOFError, JSON::ParserError, TypeError, NoMethodError
      failure(:malformed)
    end

    private

    attr_reader :request, :origins, :trusted_issuers, :now

    def failure(code)
      MdocVerifier::Result.new(success: false, error: code, elements: {})
    end

    # base64 of PKIdentityDocument.encryptedData: a CBOR HPKE envelope.
    def apple_identity_document(response)
      key = Config.apple_private_key
      raise Error.new(:not_configured) if key.nil?
      envelope = CBOR.decode(Base64.decode64(response.to_s))
      params = envelope['params'].to_h
      raise Error.new(:format) if envelope['algorithm'] != APPLE_ALGORITHM || params['mode'] != 0

      transcript, info = apple_transcript(key, params)
      plaintext = Hpke.open(
        recipient_key: key, enc: params['pkEm'], info:, ciphertext: envelope['data'],
      )
      [CBOR.encode(CBOR.decode(plaintext).fetch('identity')), [transcript]]
    end

    # As Apple's sample response settles it: the key hash is SHA-256 of the
    # uncompressed point, the nonce is the bytes given to PKIdentityRequest,
    # and HPKE's info is the encoded transcript.
    # https://developer.apple.com/sample-code/wallet/identity_verification_sample.zip
    def apple_transcript(key, params)
      key_hash = OpenSSL::Digest::SHA256.digest(key.public_key.to_octet_string(:uncompressed))
      raise Error.new(:recipient_key) if key_hash != params['pkRHash']

      transcript = SessionTranscript.apple_in_app(
        nonce: request.nonce.b, merchant_id: Config.apple_merchant_id,
        team_id: Config.apple_team_id, public_key_hash: key_hash
      )
      info = CBOR.encode(transcript)
      if OpenSSL::Digest::SHA256.digest(info) != params['infoHash']
        raise Error.new(:session_transcript)
      end
      [transcript, info]
    end

    # { "response": base64url CBOR ["dcapi", { "enc", "cipherText" }] }
    def org_iso_mdoc(response)
      encrypted = CBOR.decode(Jose.decode64(data(response)['response']))
      raise Error.new(:format) if !encrypted.is_a?(Array) || encrypted[0] != 'dcapi'
      key = request.encryption_key
      failure = nil
      origins.each do |origin|
        transcript = SessionTranscript.iso_dcapi(
          encryption_info: request.iso_encryption_info, origin:,
        )
        plaintext = Hpke.open(
          recipient_key: key, enc: encrypted[1]['enc'], info: CBOR.encode(transcript),
          ciphertext: encrypted[1]['cipherText']
        )
        return [plaintext, [transcript]]
      rescue Error => error
        failure = error
      end
      raise failure || Error.new(:origin)
    end

    # { "response": "<JWE>" } whose payload is { "vp_token": { "<id>": ["<base64url>"] } }
    def openid4vp_dc_api(response)
      key = request.encryption_key
      payload = JSON.parse(Jose.decrypt(data(response)['response'], key))
      presentations = payload['vp_token'].to_h.values.flatten
      raise Error.new(:malformed) if presentations.size != 1

      thumbprint = Jose.thumbprint(Jose.public_jwk(key))
      transcripts = origins.map do |origin|
        SessionTranscript.openid4vp_dcapi(origin:, nonce: request.nonce, jwk_thumbprint: thumbprint)
      end
      [Jose.decode64(presentations.first), transcripts]
    end

    def data(response)
      response = JSON.parse(response) if response.is_a?(String)
      response = response.to_h
      inner = response['data'] || response
      inner = JSON.parse(inner) if inner.is_a?(String)
      inner.to_h
    end
  end
end
