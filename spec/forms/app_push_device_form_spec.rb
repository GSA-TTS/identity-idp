require 'rails_helper'

RSpec.describe AppPushDeviceForm do
  let(:user) { create(:user) }
  let(:device) { create(:device, user:) }
  let(:token) { SecureRandom.hex(32) }
  let(:params) do
    { platform: 'ios', token:, environment: 'production', kinds: %w[sign_in account_change] }
  end

  subject(:form) { described_class.new(user:, device:) }

  describe '#submit' do
    it 'registers the phone for the account' do
      result = form.submit(**params)

      expect(result.to_h).to eq(
        success: true,
        platform: 'ios',
        environment: 'production',
        kinds: %w[sign_in account_change],
        previews: false,
        replaced: false,
      )
      expect(user.app_push_devices.sole).to have_attributes(
        device:,
        platform: 'ios',
        environment: 'production',
        token:,
        kinds: %w[sign_in account_change],
        previews: false,
      )
    end

    it 'keeps the case of an FCM token' do
      token = "#{'aB' * 11}:APA91b#{'xY_-' * 33}"
      form.submit(**params, platform: 'android', token:)

      expect(user.app_push_devices.sole.token).to eq(token)
    end

    it 'updates the phone when the same token is sent again' do
      form.submit(**params)
      result = form.submit(**params, kinds: %w[account_change], previews: true)

      expect(result.to_h).to include(success: true, kinds: %w[account_change], previews: true)
      expect(user.app_push_devices.sole).to have_attributes(
        kinds: %w[account_change],
        previews: true,
      )
    end

    it 'keeps a phone with no kinds, so the switches can all be off' do
      expect(form.submit(**params, kinds: []).success?).to eq(true)
      expect(user.app_push_devices.sole.kinds).to eq([])
    end

    it 'ignores kinds it does not know' do
      form.submit(**params, kinds: %w[sign_in from_a_newer_app])

      expect(user.app_push_devices.sole.kinds).to eq(%w[sign_in])
    end

    it 'replaces the previous token and never holds two' do
      form.submit(**params)
      new_token = SecureRandom.hex(32)
      result = form.submit(**params, token: new_token, previous: token)

      expect(result.to_h).to include(success: true, replaced: true)
      expect(user.app_push_devices.sole.token).to eq(new_token)
    end

    it 'does not remove a previous token that belongs to another account' do
      other = create(:app_push_device)
      result = form.submit(**params, previous: other.token)

      expect(result.to_h).to include(success: true, replaced: false)
      expect(AppPushDevice.exists?(other.id)).to eq(true)
    end

    it 'moves a token that was registered to another account' do
      other = create(:app_push_device, token:)
      form.submit(**params)

      expect(AppPushDevice.where(user: other.user)).to be_empty
      expect(user.app_push_devices.sole).to have_attributes(token:, device:)
    end

    it 'starts with nothing unread, even on a phone another account used before' do
      create(:app_push_device, token:, created_at: 2.days.ago)
      create(:event, user:, event_type: :password_changed, created_at: 1.day.ago)
      form.submit(**params)

      expect(AppNotices.new(user.reload).unread_count).to eq(0)
    end

    it 'keeps what is unread when a phone changes its switches' do
      create(:app_push_device, user:, token:, created_at: 2.days.ago)
      create(:event, user:, event_type: :password_changed, created_at: 1.day.ago)
      form.submit(**params)

      expect(AppNotices.new(user.reload).unread_count).to eq(1)
    end

    it 'keeps only the most recently registered phones' do
      stub_const('AppPushDevice::MAX_PER_USER', 2)
      oldest = create(:app_push_device, user:, updated_at: 2.days.ago)
      newer = create(:app_push_device, user:, updated_at: 1.day.ago)
      form.submit(**params)

      expect(user.app_push_devices.pluck(:token)).to contain_exactly(newer.token, token)
      expect(AppPushDevice.exists?(oldest.id)).to eq(false)
    end

    it 'treats any other environment as production' do
      form.submit(**params, environment: 'sandbox')

      expect(user.app_push_devices.sole.environment).to eq('production')
    end

    [
      ['an unknown platform', { platform: 'windows' }, { platform: { inclusion: true } }],
      ['no platform', { platform: nil }, { platform: { inclusion: true } }],
      ['no token', { token: nil }, { token: { invalid: true } }],
      ['a short token', { token: 'abc' }, { token: { invalid: true } }],
      ['a token with a line break', { token: "#{'a' * 64}\n" },
       { token: { invalid: true } }],
      ['a token too long to index', { token: 'a' * 2049 }, { token: { invalid: true } }],
      ['no kinds', { kinds: nil }, { kinds: { blank: true } }],
    ].each do |description, change, error_details|
      it "refuses #{description}" do
        result = form.submit(**params, **change)

        expect(result.success?).to eq(false)
        expect(result.to_h[:error_details]).to eq(error_details)
        expect(user.app_push_devices).to be_empty
      end
    end

    it 'never returns the token, so it cannot reach analytics' do
      expect(form.submit(**params).to_h.to_s).not_to include(token)
      expect(form.submit(**params, platform: token).to_h.to_s).not_to include(token)
    end
  end
end
