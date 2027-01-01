require 'rails_helper'

RSpec.describe NativeAppAssociationPresenter do
  subject(:presenter) { described_class.new }

  let(:ios_app_ids) { ['ABCDE12345.gov.login.app'] }
  let(:fingerprint) do
    '14:6D:E9:83:C5:73:06:50:D8:EE:B9:95:2F:34:FC:64:' \
      '16:A0:83:42:E6:1D:BE:A8:8A:04:96:B2:3F:CF:44:E5'
  end
  let(:android_apps) do
    [{ 'package_name' => 'gov.login.app', 'sha256_cert_fingerprints' => [fingerprint] }]
  end

  before do
    allow(IdentityConfig.store).to receive(:native_app_ios_app_ids).and_return(ios_app_ids)
    allow(IdentityConfig.store).to receive(:native_app_android_apps).and_return(android_apps)
  end

  describe '#apple_app_site_association' do
    it 'lists the configured apps for passkeys and for links' do
      stub_const("#{described_class}::APP_LINK_PATHS", ['/for/the/app'])

      expect(presenter.apple_app_site_association).to eq(
        applinks: { details: [{ appIDs: ios_app_ids, components: [{ '/': '/for/the/app' }] }] },
        webcredentials: { apps: ios_app_ids },
      )
    end

    it 'leaves links that the app cannot finish to the browser' do
      links = presenter.apple_app_site_association[:applinks][:details]
        .flat_map { |details| details[:components].map { |component| component[:/] } }
      opens_app = ->(path) { links.any? { |link| File.fnmatch?(link, path) } }

      # An agency's sign-in, and the link that confirms the email address of a new account
      expect(opens_app.call('/openid_connect/authorize')).to eq(false)
      expect(opens_app.call('/api/saml/auth2027')).to eq(false)
      expect(opens_app.call('/sign_up/email/confirm')).to eq(false)

      # The link that adds an email address to an account the app made
      expect(opens_app.call('/add/email/confirm')).to eq(true)
    end

    it 'gives the app no links while none are listed' do
      stub_const("#{described_class}::APP_LINK_PATHS", [])

      expect(presenter.apple_app_site_association[:applinks]).to eq(details: [])
    end
  end

  describe '#asset_links' do
    it 'lists the configured apps with both relations' do
      expect(presenter.asset_links).to eq(
        [
          {
            relation: [
              'delegate_permission/common.handle_all_urls',
              'delegate_permission/common.get_login_creds',
            ],
            target: {
              namespace: 'android_app',
              package_name: 'gov.login.app',
              sha256_cert_fingerprints: [fingerprint],
            },
          },
        ],
      )
    end
  end

  describe '#android_webauthn_origins' do
    it 'encodes each signing certificate fingerprint as an apk-key-hash origin' do
      expect(presenter.android_webauthn_origins).to eq(
        ['android:apk-key-hash:FG3pg8VzBlDY7rmVLzT8ZBagg0LmHb6oigSWsj_PROU'],
      )
    end
  end
end
