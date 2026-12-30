# frozen_string_literal: true

module Idv
  # The link a hand-off page gives to open the native app. On an iPhone, and
  # in the QR code a computer shows, it is the https link that the association
  # files give to the app. On an Android phone, where the app's package is
  # configured, it is the same link written as an intent for that package, so
  # that Chrome opens the app on a tap and opens the https link itself when the
  # app is not installed (https://developer.chrome.com/docs/android/intents).
  module NativeAppLink
    module_function

    # @param [String] url The https link the association files name
    # @param [String, nil] platform One of Idv::PassportChipOffer::PLATFORMS
    # @return [String]
    def for(url, platform:)
      package = android_package
      return url if platform != 'android' || package.blank?
      uri = URI.parse(url)
      return url if uri.scheme != 'https'
      path = "#{uri.host}#{uri.path}#{"?#{uri.query}" if uri.query}"
      fallback = CGI.escape(url)
      "intent://#{path}#Intent;scheme=https;package=#{package};" \
        "S.browser_fallback_url=#{fallback};end"
    end

    def android_package
      name = IdentityConfig.store.native_app_android_apps.first&.dig('package_name').to_s
      name if name.match?(/\A[A-Za-z]\w*(\.[A-Za-z]\w*)+\z/)
    end
  end
end
