# frozen_string_literal: true

class NativeAppAssociationPresenter
  ANDROID_RELATIONS = [
    'delegate_permission/common.handle_all_urls',
    'delegate_permission/common.get_login_creds',
  ].freeze

  # An iPhone that has the app opens these addresses in it instead of the browser, so only list one
  # that the app's store build can finish. It can't finish a sign-in to an agency's website
  # (/openid_connect/authorize) or confirm a new account's email address (/sign_up/email/confirm).
  # It would open its start page, and what the address carried would be lost.
  APP_LINK_PATHS = [
    '/add/email/confirm',
    '/verify/digital_id',
    '/verify/passport_chip',
  ].freeze

  def apple_app_site_association
    {
      applinks: { details: app_links },
      webcredentials: { apps: ios_app_ids },
    }
  end

  def asset_links
    android_apps.map do |app|
      {
        relation: ANDROID_RELATIONS,
        target: {
          namespace: 'android_app',
          package_name: app['package_name'],
          sha256_cert_fingerprints: Array(app['sha256_cert_fingerprints']),
        },
      }
    end
  end

  def android_webauthn_origins
    android_apps.flat_map do |app|
      Array(app['sha256_cert_fingerprints']).map do |fingerprint|
        digest = [fingerprint.delete(':')].pack('H*')
        "android:apk-key-hash:#{Base64.urlsafe_encode64(digest, padding: false)}"
      end
    end
  end

  private

  # There's no entry without an address, since Apple doesn't say what an entry with none means.
  def app_links
    return [] if APP_LINK_PATHS.empty?

    [{ appIDs: ios_app_ids, components: APP_LINK_PATHS.map { |path| { '/': path } } }]
  end

  def ios_app_ids
    IdentityConfig.store.native_app_ios_app_ids
  end

  def android_apps
    IdentityConfig.store.native_app_android_apps
  end
end
