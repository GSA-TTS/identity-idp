require 'rails_helper'

RSpec.describe AppPush do
  include ActiveJob::TestHelper

  let(:enabled) { true }
  let(:user) { create(:user, email_language: 'es') }
  let(:id) { 'Zk3_abcdefgh' }

  before do
    ActiveJob::Base.queue_adapter = :test
    allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(enabled)
  end

  def bodies
    enqueued_jobs.map { |job| ActiveJob::Arguments.deserialize(job['arguments']).first[:body] }
  end

  describe '.notify' do
    it 'queues one alert for each phone that wants the kind', :freeze_time do
      phone = create(:app_push_device, user:)
      create(:app_push_device, user:, kinds: ['account_change'])
      create(:app_push_device)

      AppPush.notify(user:, kind: 'sign_in', id:, badge: 3)

      expect(AppPushJob).to have_been_enqueued.once.with(
        push_device_id: phone.id,
        user_id: user.id,
        kind: 'sign_in',
        id:,
        badge: 3,
        body: 'Nuevo inicio de sesión en su cuenta.',
        expires_at: 1.hour.from_now,
      )
    end

    it 'says what happened only to a phone set to show details, in the person’s language' do
      create(:app_push_device, user:, previews: false)
      create(:app_push_device, user:, previews: true)

      AppPush.notify(user:, kind: 'sign_in', id:) { "details in #{I18n.locale}" }

      expect(bodies).to contain_exactly('Nuevo inicio de sesión en su cuenta.', 'details in es')
    end

    it 'does not work out the details when no phone shows them' do
      create(:app_push_device, user:, previews: false)

      expect { |block| AppPush.notify(user:, kind: 'sign_in', id:, &block) }.not_to yield_control
    end

    it 'sends the fixed line when there are no details to show' do
      create(:app_push_device, user:, previews: true)

      AppPush.notify(user:, kind: 'sign_in', id:)

      expect(bodies).to eq(['Nuevo inicio de sesión en su cuenta.'])
    end

    it 'leaves out the phone the person is using, and no other' do
      in_use = create(:app_push_device, user:, device: create(:device, user:))
      other = create(:app_push_device, user:, device: create(:device, user:))
      unknown = create(:app_push_device, user:, device: nil)

      AppPush.notify(user:, kind: 'sign_in', id:, except_device: in_use.device)

      expect(AppPushJob).to have_been_enqueued.twice
      expect(AppPushJob).to have_been_enqueued.with(hash_including(push_device_id: other.id))
      expect(AppPushJob).to have_been_enqueued.with(hash_including(push_device_id: unknown.id))
    end

    it 'queues nothing if the change it is about is rolled back' do
      create(:app_push_device, user:)

      User.transaction do
        AppPush.notify(user:, kind: 'account_change', id:)
        expect(AppPushJob).not_to have_been_enqueued
        raise ActiveRecord::Rollback
      end

      expect(AppPushJob).not_to have_been_enqueued
    end

    it 'queues after the change it is about is saved' do
      create(:app_push_device, user:)

      User.transaction { AppPush.notify(user:, kind: 'account_change', id:) }

      expect(AppPushJob).to have_been_enqueued.once
    end

    context 'when an account has had too many alerts' do
      let(:analytics) { FakeAnalytics.new }

      before do
        allow(IdentityConfig.store).to receive(:native_app_push_rate_limit_max_requests)
          .and_return(2)
        create(:app_push_device, user:)
        allow(Analytics).to receive(:new).with(hash_including(user:)).and_return(analytics)
      end

      it 'stops, and says so' do
        3.times { AppPush.notify(user:, kind: 'sign_in', id:) }

        expect(AppPushJob).to have_been_enqueued.twice
        expect(analytics).to have_logged_event(
          :app_push_sent, success: false, kind: 'sign_in', error: :rate_limited
        ).once
      end

      it 'still sends other kinds, and to other accounts' do
        other = create(:app_push_device).user
        3.times { AppPush.notify(user:, kind: 'sign_in', id:) }

        expect { AppPush.notify(user:, kind: 'account_change', id:) }
          .to have_enqueued_job(AppPushJob).once
        expect { AppPush.notify(user: other, kind: 'sign_in', id:) }
          .to have_enqueued_job(AppPushJob).once
      end
    end

    context 'when the feature is off' do
      let(:enabled) { false }

      it 'queues nothing' do
        create(:app_push_device, user:)

        expect { |block| AppPush.notify(user:, kind: 'sign_in', id:, &block) }.not_to yield_control
        expect(AppPushJob).not_to have_been_enqueued
      end
    end
  end

  describe '.adapter' do
    it 'keeps alerts here unless a server is set up to send them' do
      expect(AppPush.adapter).to be_a(AppPush::TestAdapter)
    end

    it 'sends them through AWS when asked to' do
      allow(IdentityConfig.store).to receive(:native_app_push_adapter).and_return(:pinpoint)

      expect(AppPush.adapter).to be_a(AppPush::PinpointAdapter)
    end
  end
end
