# frozen_string_literal: true

module SmartAppBannerHelper
  # Safari on iPhone shows its own app banner for this tag. It is left out while someone is signing
  # in to an agency, because the app can't take them back to that agency.
  def smart_app_banner_tag
    app_store_id = IdentityConfig.store.native_app_ios_app_store_id
    return if app_store_id.blank? || decorated_sp_session.sp_name.present?

    tag.meta(name: 'apple-itunes-app', content: "app-id=#{app_store_id}")
  end
end
