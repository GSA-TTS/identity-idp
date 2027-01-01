require 'rails_helper'

RSpec.describe AppPushJob do
  include ActiveJob::TestHelper

  let(:analytics) { FakeAnalytics.new }
  let(:enabled) { true }
  let(:push_device) { create(:app_push_device) }
  let(:user) { push_device.user }
  let(:expires_at) { 1.hour.from_now }
  let(:status) { :sent }
  let(:adapter) do
    instance_double(
      AppPush::PinpointAdapter,
      deliver: AppPush::Response.new(status:, extra: { status_code: 200 }),
    )
  end
  let(:args) do
    {
      push_device_id: push_device.id,
      user_id: user.id,
      kind: 'sign_in',
      id: 'Zk3_abcdefgh',
      badge: 1,
      body: 'New sign-in to your account.',
      expires_at:,
    }
  end

  before do
    ActiveJob::Base.queue_adapter = :test
    allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(enabled)
    allow(Analytics).to receive(:new).with(hash_including(user:)).and_return(analytics)
  end

  it 'sends the alert to the phone' do
    AppPush::TestAdapter.deliveries.clear

    AppPushJob.perform_now(**args)

    delivery = AppPush::TestAdapter.deliveries.sole
    expect(delivery.push_device).to eq(push_device)
    expect(delivery.message).to have_attributes(
      kind: 'sign_in', id: 'Zk3_abcdefgh', badge: 1, body: 'New sign-in to your account.',
    )
  end

  context 'with a server that sends' do
    before { allow(AppPush).to receive(:adapter).and_return(adapter) }

    it 'logs that it was sent, without the token or the words' do
      AppPushJob.perform_now(**args)

      expect(analytics).to have_logged_event(
        :app_push_sent,
        success: true,
        kind: 'sign_in',
        platform: 'ios',
        attempt: 1,
        status_code: 200,
      )
    end

    it 'sends nothing once the phone has signed out' do
      push_device.destroy

      AppPushJob.perform_now(**args)

      expect(adapter).not_to have_received(:deliver)
    end

    it 'sends nothing once the phone belongs to another account' do
      push_device.update!(user: create(:user))

      AppPushJob.perform_now(**args)

      expect(adapter).not_to have_received(:deliver)
    end

    context 'when it is too late to be useful' do
      let(:expires_at) { 1.second.ago }

      it 'sends nothing, and says so' do
        AppPushJob.perform_now(**args)

        expect(adapter).not_to have_received(:deliver)
        expect(analytics).to have_logged_event(
          :app_push_sent,
          success: false,
          kind: 'sign_in',
          platform: 'ios',
          attempt: 1,
          error: :expired,
        )
      end
    end

    context 'when the app is gone from the phone' do
      let(:status) { :dead_token }

      it 'forgets the phone' do
        AppPushJob.perform_now(**args)

        expect(AppPushDevice.exists?(push_device.id)).to eq(false)
      end
    end

    context 'when the alert is refused for another reason' do
      let(:status) { :permanent_failure }

      it 'keeps the phone and does not try again' do
        expect { AppPushJob.perform_now(**args) }.not_to have_enqueued_job

        expect(AppPushDevice.exists?(push_device.id)).to eq(true)
      end
    end

    context 'when sending fails for now' do
      let(:status) { :temporary_failure }

      it 'tries five times, then gives up quietly and keeps the phone' do
        perform_enqueued_jobs { AppPushJob.perform_later(**args) }

        expect(adapter).to have_received(:deliver).exactly(5).times
        expect(analytics).to have_logged_event(
          :app_push_sent,
          success: false,
          kind: 'sign_in',
          platform: 'ios',
          attempt: 5,
          status_code: 200,
          error: :temporary_failure,
        )
        expect(AppPushDevice.exists?(push_device.id)).to eq(true)
      end
    end

    context 'when the feature is off' do
      let(:enabled) { false }

      it 'sends nothing' do
        AppPushJob.perform_now(**args)

        expect(adapter).not_to have_received(:deliver)
      end
    end
  end
end
