require 'rails_helper'

RSpec.describe Idv::NativeAppLink do
  let(:url) { 'https://idp.example.gov/verify/passport_chip?document-capture-session=abc-123' }
  let(:android_apps) do
    [{ 'package_name' => 'gov.login.app', 'sha256_cert_fingerprints' => ['AA:BB'] }]
  end

  before do
    allow(IdentityConfig.store).to receive(:native_app_android_apps).and_return(android_apps)
  end

  it 'is an intent for the app on Android, falling back to the same https link' do
    expect(described_class.for(url, platform: 'android')).to eq(
      "intent://idp.example.gov/verify/passport_chip?document-capture-session=abc-123\
#Intent;scheme=https;package=gov.login.app;S.browser_fallback_url=#{CGI.escape(url)};end",
    )
  end

  %w[iphone desktop].each do |platform|
    it "is the https link on #{platform}" do
      expect(described_class.for(url, platform:)).to eq(url)
    end
  end

  it 'is the https link when no platform is known' do
    expect(described_class.for(url, platform: nil)).to eq(url)
  end

  context 'with no Android app configured' do
    let(:android_apps) { [] }

    it 'is the https link' do
      expect(described_class.for(url, platform: 'android')).to eq(url)
    end
  end

  context 'with a package name that could break out of the intent' do
    let(:android_apps) do
      [{ 'package_name' => 'gov.login;S.x=y', 'sha256_cert_fingerprints' => [] }]
    end

    it 'is the https link' do
      expect(described_class.for(url, platform: 'android')).to eq(url)
    end
  end

  it 'leaves a link that is not https alone' do
    plain = 'http://localhost:3000/verify/passport_chip?document-capture-session=abc'

    expect(described_class.for(plain, platform: 'android')).to eq(plain)
  end
end
