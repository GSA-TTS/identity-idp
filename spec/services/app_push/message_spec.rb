require 'rails_helper'

RSpec.describe AppPush::Message, :freeze_time do
  let(:badge) { 1 }
  subject(:message) do
    described_class.new(
      kind: 'sign_in',
      id: 'Zk3_abcdefgh',
      badge:,
      body: 'New sign-in to your account.',
      expires_at: 1.hour.from_now,
    )
  end

  # The app and its mock server use these exact payloads (docs/production/alerts.md in
  # slavingia/gsa).
  it 'builds the payload the app reads from Apple' do
    expect(JSON.parse(message.apns.to_json)).to eq(
      'aps' => {
        'alert' => { 'title' => 'Login.gov', 'body' => 'New sign-in to your account.' },
        'sound' => 'default',
        'badge' => 1,
        'thread-id' => 'sign_in',
        'interruption-level' => 'active',
      },
      'login' => { 'v' => 1, 'kind' => 'sign_in', 'id' => 'Zk3_abcdefgh' },
    )
  end

  it 'builds the payload the app reads from Google' do
    expect(JSON.parse(message.fcm.to_json)).to eq(
      'message' => {
        'notification' => { 'title' => 'Login.gov', 'body' => 'New sign-in to your account.' },
        'data' => { 'login' => '{"v":1,"kind":"sign_in","id":"Zk3_abcdefgh"}' },
        'android' => {
          'ttl' => '3600s',
          'collapse_key' => 'Zk3_abcdefgh',
          'priority' => 'HIGH',
          'notification' => { 'channel_id' => 'security', 'notification_count' => 1 },
        },
      },
    )
  end

  context 'without a badge' do
    let(:badge) { nil }

    it 'leaves the number on the icon alone' do
      expect(message.apns[:aps]).not_to have_key(:badge)
      expect(message.fcm.dig(:message, :android, :notification)).to eq(channel_id: 'security')
    end
  end

  it 'has a channel, and a line in every language, for every kind a phone can ask for' do
    AppPushDevice::KINDS.each do |kind|
      expect(described_class::ANDROID_CHANNELS).to have_key(kind)
      lines = I18n.available_locales.map do |locale|
        I18n.with_locale(locale) { described_class.fixed_line(kind) }
      end
      expect(lines.uniq.length).to eq(I18n.available_locales.length)
    end
  end
end
