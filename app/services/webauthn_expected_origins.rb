# frozen_string_literal: true

# The origins a passkey ceremony may come from: the site itself and, when turned on, the Android
# apps named in native_app_android_apps, which Credential Manager identifies by the SHA-256 of
# their signing certificate.
class WebauthnExpectedOrigins
  attr_reader :web_origin

  def initialize(web_origin)
    @web_origin = web_origin
  end

  def origins
    return [web_origin] if !native_app_origins_enabled?
    [web_origin, *android_app_origins]
  end

  def verification_options
    return {} if !native_app_origins_enabled?
    { rp_id: URI.parse(web_origin).host }
  end

  private

  def android_app_origins
    IdentityConfig.store.native_app_android_apps.flat_map do |app|
      Array(app['sha256_cert_fingerprints']).map do |fingerprint|
        digest = [fingerprint.delete(':')].pack('H*')
        "android:apk-key-hash:#{Base64.urlsafe_encode64(digest, padding: false)}"
      end
    end
  end

  def native_app_origins_enabled?
    IdentityConfig.store.webauthn_native_app_origins_enabled
  end
end
