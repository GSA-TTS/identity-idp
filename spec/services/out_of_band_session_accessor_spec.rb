require 'rails_helper'

RSpec.describe OutOfBandSessionAccessor do
  let(:session_uuid) { SecureRandom.uuid }
  let(:profile_id) { 123 }

  # This test uses a separate writer instance to write test data to the session store.
  # The OutOfBandSessionAccessor memoizes the data that it reads from the session.
  # Writes require reads to merge test data properly for subsequent writes.
  subject(:writer_instance) { described_class.new(session_uuid) }

  subject(:store) { described_class.new(session_uuid) }

  around do |ex|
    REDIS_POOL.with { |client| client.flushdb }
    ex.run
    REDIS_POOL.with { |client| client.flushdb }
  end

  describe '#ttl' do
    it 'returns the remaining time-to-live of the session data in redis' do
      store.put_pii(
        profile_id: profile_id,
        pii: { first_name: 'Fakey' },
        expiration: 5.minutes.in_seconds,
      )

      expect(store.ttl).to be_within(1).of(5.minutes.in_seconds)
    end
  end

  describe '#load_web_locale' do
    it 'loads the web_locale from the session' do
      writer_instance.put_locale('es')

      web_locale = store.load_web_locale
      expect(web_locale).to eq('es')
    end
  end

  describe '#load_pii' do
    it 'loads PII from the session' do
      writer_instance.put_pii(
        profile_id: profile_id,
        pii: { dob: '1970-01-01' },
        expiration: 5.minutes.in_seconds,
      )

      pii = store.load_pii(profile_id)
      expect(pii).to be_kind_of(Pii::Attributes)
      expect(pii.dob).to eq('1970-01-01')
    end
  end

  describe '#load_x509' do
    it 'loads X509 attributes from the session' do
      writer_instance.put_x509({ subject: 'O=US, OU=DoD, CN=John.Doe.1234' }, 5.minutes.in_seconds)

      x509 = store.load_x509
      expect(x509).to be_kind_of(X509::Attributes)
      expect(x509.subject).to eq('O=US, OU=DoD, CN=John.Doe.1234')
    end
  end

  describe '#authentication_event_at' do
    it 'loads the latest non-remember-device authentication event from the session' do
      authentication_event_at = Time.zone.parse('2026-07-01 12:00:00')
      write_out_of_band_user_session(
        session_uuid:,
        user_session: {
          auth_events: [
            {
              auth_method: TwoFactorAuthenticatable::AuthMethod::SMS,
              at: authentication_event_at,
            },
            {
              auth_method: TwoFactorAuthenticatable::AuthMethod::REMEMBER_DEVICE,
              at: Time.zone.now,
            },
          ],
        },
      )

      expect(store.authentication_event_at).to eq(authentication_event_at)
    end
  end

  describe '#load_site_key' do
    let(:user) { create(:user) }
    let(:created) { create_site_key(user) }

    it 'loads the cached site key when the fingerprint matches' do
      writer_instance.put_site_key(created.private_key, 5.minutes.in_seconds, user:)

      expect(store.load_site_key(user:)).to eq(created.private_key)
    end

    it 'forwards analytics when cached key decryption fails' do
      writer_instance.put_site_key(created.private_key, 5.minutes.in_seconds, user:)
      analytics = FakeAnalytics.new
      allow_any_instance_of(SessionEncryptor).to receive(:kms_decrypt)
        .and_raise(Encryption::EncryptionError, 'kms down')

      expect(store.load_site_key(user:, analytics:)).to be_nil
      expect(analytics).to have_logged_event(
        :site_key_unlock_failed, error: 'kms down', replaced: false
      )
    end
  end

  describe '#destroy' do
    it 'destroys the session' do
      writer_instance.put_pii(
        profile_id: profile_id,
        pii: { first_name: 'Fakey' },
        expiration: 5.minutes.in_seconds,
      )
      store.destroy

      expect(store.load_pii(profile_id)).to be_nil
    end
  end
end
