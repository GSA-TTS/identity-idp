# frozen_string_literal: true

# Monkey-patch Capybara's ChromeDriver#reset! for Chrome 158+.
#
# Capybara 3.40.0 clears cookies and storage between examples with
# `Storage.clearDataForOrigin` and the origin '*'. Chrome 158 and later reject that origin with
# "invalid argument: * is not a valid URL", which fails every JavaScript feature spec at the end of
# the example. When the wildcard is rejected, clear all cookies and the local storage of the page
# that was open before the reset instead.
#
# This mirrors the upstream fix, which is not yet released. Remove this file once Capybara ships it.
#
# See: https://github.com/teamcapybara/capybara/issues/2865
# See: https://github.com/teamcapybara/capybara/commit/0a1a87bbc

module Extensions
  module CapybaraChromeWildcardOriginReset
    def reset!
      if @browser
        # Capybara keeps the first window and closes the rest
        switch_to_window(window_handles.first)
        @reset_origin = page_origin
      end
      super
    ensure
      @reset_origin = nil
    end

    def execute_cdp(cmd, params = {})
      super
    rescue ::Selenium::WebDriver::Error::InvalidArgumentError
      raise unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

      super('Network.clearBrowserCookies', {})
      return unless @reset_origin && params[:storageTypes].to_s.include?('local_storage')

      super('Storage.clearDataForOrigin', { origin: @reset_origin, storageTypes: 'local_storage' })
    end

    private

    def page_origin
      origin = Addressable::URI.parse(current_url)&.origin
      origin if origin&.start_with?('http')
    rescue StandardError
      nil
    end
  end

  if Gem::Version.new(Capybara::VERSION) <= Gem::Version.new('3.40.0')
    Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeWildcardOriginReset)
  end
end
