require 'rails_helper'

RSpec.describe SignUpEmailCode do
  subject(:email_code) { described_class.new(session) }

  let(:session) { {} }

  def store(code: '012345')
    email_code.store(email: 'a@example.com', terms_accepted: true, code:, email_address_id: 1)
  end

  describe '.generate' do
    it 'returns six digits' do
      expect(described_class.generate).to match(/\A\d{6}\z/)
    end
  end

  it 'is not pending until a code is stored' do
    expect(email_code).not_to be_pending

    store

    expect(email_code).to be_pending
    email_code.clear
    expect(email_code).not_to be_pending
  end

  it 'matches only the code it stored' do
    store

    expect(email_code.matches?('012345')).to eq(true)
    expect(email_code.matches?('012346')).to eq(false)
  end

  it 'does not keep the code itself' do
    store

    expect(session.to_json).not_to include('012345')
  end

  it 'matches nothing when no code was sent' do
    store(code: nil)

    expect(email_code.matches?('')).to eq(false)
    expect(email_code.matches?('012345')).to eq(false)
    expect(email_code.email_address).to be_nil
  end

  it 'expires after the configured time' do
    store

    travel_to(14.minutes.from_now) { expect(email_code).not_to be_expired }
    travel_to(15.minutes.from_now + 1.second) { expect(email_code).to be_expired }
  end

  it 'survives the session encryptor, with the email address encrypted separately' do
    session.deep_stringify_keys!
    store
    encryptor = SessionEncryptor.new

    loaded = encryptor.load(encryptor.dump(session.deep_stringify_keys))

    expect(described_class.new(loaded).email).to eq('a@example.com')
    expect(described_class.new(loaded).matches?('012345')).to eq(true)
  end
end
