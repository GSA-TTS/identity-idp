require 'rails_helper'

RSpec.describe AppNotices do
  let(:user) { create(:user) }
  subject(:notices) { described_class.new(user) }

  def event(event_type, **attributes)
    create(:event, user:, event_type:, **attributes)
  end

  it 'lists only events the account can have, under kinds a phone can ask for' do
    # An agency's message is not an account event, so it is the one kind with none
    expect(described_class::EVENT_TYPES.keys).to eq(AppPushDevice::KINDS - ['agency_message'])
    expect(Event.event_types.keys).to include(*described_class::EVENT_TYPES.values.flatten)
  end

  describe '#list' do
    it 'lists sign-ins and changes, newest first, in the shape the app reads' do
      event(:sign_in_after_2fa, created_at: Time.zone.parse('2027-01-01T10:00:00Z'))
      event(:password_changed, created_at: Time.zone.parse('2027-01-01T11:00:00Z'))

      expect(notices.list.map(&:to_h)).to match(
        [
          {
            id: a_string_matching(/\A[A-Za-z0-9_-]{8,64}\z/),
            kind: 'account_change',
            at: '2027-01-01T11:00:00Z',
            text: 'Password changed',
          },
          {
            id: a_string_matching(/\A[A-Za-z0-9_-]{8,64}\z/),
            kind: 'sign_in',
            at: '2027-01-01T10:00:00Z',
            text: 'Signed in with second factor',
          },
        ],
      )
    end

    it 'gives a line the same id each time, and no two lines the same one' do
      2.times { event(:sign_in_after_2fa) }

      ids = notices.list.map(&:id)

      expect(ids.uniq.length).to eq(2)
      expect(described_class.new(user).list.map(&:id)).to eq(ids)
    end

    it 'leaves out steps on the way, and other accounts' do
      event(:sign_in_before_2fa)
      event(:sign_in_unsuccessful_2fa)
      event(:account_created)
      create(:event, user: create(:user), event_type: :password_changed)

      expect(notices.list).to be_empty
    end

    it 'stops at the 50 newest' do
      stub_const('AppNotices::MAX_LISTED', 2)
      event(:sign_in_after_2fa, created_at: 3.days.ago)
      event(:phone_added, created_at: 2.days.ago)
      event(:phone_removed, created_at: 1.day.ago)

      expect(notices.list.map(&:text)).to eq(['Phone number removed', 'Phone number added'])
    end

    it 'is in the language of the request' do
      event(:password_changed)

      text = I18n.with_locale(:fr) { notices.list.sole.text }

      expect(text).to eq('Mot de passe modifié')
    end
  end

  describe '#unread_count' do
    it 'counts what came after the phone was registered' do
      event(:password_changed, created_at: 2.hours.ago)
      create(:app_push_device, user:, created_at: 1.hour.ago)
      expect(notices.unread_count).to eq(0)

      event(:sign_in_after_2fa)
      event(:sign_in_before_2fa)
      expect(described_class.new(user.reload).unread_count).to eq(1)
    end

    it 'is the same on every phone: what came after the list was last opened on any of them' do
      create(:app_push_device, user:, created_at: 3.hours.ago)
      create(:app_push_device, user:, created_at: 1.hour.ago)
      event(:password_changed, created_at: 2.hours.ago)
      expect(notices.unread_count).to eq(1)

      notices.mark_seen
      expect(described_class.new(user.reload).unread_count).to eq(0)
    end

    it 'is nothing with no phone to show it on' do
      event(:password_changed)

      expect(notices.unread_count).to eq(0)
    end
  end

  describe '#mark_seen' do
    it 'does not make a phone look newly registered' do
      phone = create(:app_push_device, user:, updated_at: 3.days.ago)

      expect { notices.mark_seen }.not_to(change { phone.reload.updated_at })
      expect(phone.notices_seen_at).to be_within(1.minute).of(Time.zone.now)
    end
  end

  describe '#alert' do
    let(:enabled) { true }
    let(:device) { create(:device, user:) }

    before do
      allow(IdentityConfig.store).to receive(:native_app_push_enabled).and_return(enabled)
      allow(AppPush).to receive(:notify)
      create(:app_push_device, user:, created_at: 1.hour.ago)
    end

    it 'alerts every phone but the one that signed in' do
      signed_in = event(:sign_in_after_2fa, device:)

      notices.alert(signed_in)

      expect(AppPush).to have_received(:notify) do |**arguments, &details|
        expect(arguments).to eq(
          user:, kind: 'sign_in', id: notices.list.sole.id, badge: 1, except_device: device,
        )
        expect(details.call).to eq('Signed in with second factor')
      end
    end

    it 'alerts every phone to a change, even the one that made it' do
      notices.alert(event(:password_changed, device:))

      expect(AppPush).to have_received(:notify)
        .with(hash_including(kind: 'account_change', except_device: nil))
    end

    it 'is quiet about steps on the way' do
      notices.alert(event(:sign_in_before_2fa, device:))

      expect(AppPush).not_to have_received(:notify)
    end

    context 'when the feature is off' do
      let(:enabled) { false }

      it 'does nothing' do
        notices.alert(event(:password_changed, device:))

        expect(AppPush).not_to have_received(:notify)
      end
    end
  end
end
