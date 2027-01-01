# frozen_string_literal: true

class NativeAppAssociationPresenter
  ANDROID_RELATIONS = [
    'delegate_permission/common.handle_all_urls',
    'delegate_permission/common.get_login_creds',
  ].freeze

  APP_LINK_PATHS = [
    '/sign_up/email/confirm',
    '/openid_connect/authorize',
  ].freeze

  def apple_app_site_association
    {
      applinks: {
        details: [
          {
            appIDs: ios_app_ids,
            components: APP_LINK_PATHS.map { |path| { '/': path } },
          },
        ],
      },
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

  private

  def ios_app_ids
    IdentityConfig.store.native_app_ios_app_ids
  end

  def android_apps
    IdentityConfig.store.native_app_android_apps
  end
end
