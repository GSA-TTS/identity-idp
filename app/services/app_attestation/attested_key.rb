# frozen_string_literal: true

module AppAttestation
  # development is true for an iOS key made by a development build.
  # signing_cert_digests are the certificates that signed an Android app.
  AttestedKey = Struct.new(
    :platform,
    :key_id,
    :public_key,
    :app_id,
    :development,
    :signing_cert_digests,
    keyword_init: true,
  )
end
