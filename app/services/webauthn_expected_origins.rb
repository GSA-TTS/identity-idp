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
    [web_origin, *NativeAppAssociationPresenter.new.android_webauthn_origins]
  end

  def verification_options
    return {} if !native_app_origins_enabled?
    { rp_id: URI.parse(web_origin).host }
  end

  private

  def native_app_origins_enabled?
    IdentityConfig.store.webauthn_native_app_origins_enabled
  end
end
