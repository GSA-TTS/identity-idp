require 'rails_helper'

RSpec.describe PushNotification::AddressHealth do
  subject(:health) { described_class.new('https://push.example.gov') }

  before do
    REDIS_THROTTLE_POOL.with { |client| client.flushdb }
    allow(IdentityConfig.store).to receive(:risc_notifications_pause_after_failures).and_return(3)
    allow(IdentityConfig.store).to receive(:risc_notifications_pause_in_minutes).and_return(15)
  end

  it 'is not paused at first' do
    expect(health).to_not be_paused
    expect(health.paused_for).to eq(0)
  end

  it 'pauses after the limit of failures in a row' do
    2.times { health.record_failure }
    expect(health).to_not be_paused

    expect(health.record_failure).to eq(3)
    expect(health.paused_for).to be_between(14.minutes, 15.minutes)
  end

  it 'starts a new count when the server answers' do
    2.times { health.record_failure }
    health.record_answer
    2.times { health.record_failure }

    expect(health).to_not be_paused
  end

  it 'pauses again after one more failure once a pause has ended' do
    3.times { health.record_failure }
    REDIS_THROTTLE_POOL.with do |redis|
      redis.del('push-notification-paused:https://push.example.gov')
    end
    expect(health).to_not be_paused

    health.record_failure
    expect(health).to be_paused
  end

  it 'counts each address by itself' do
    3.times { health.record_failure }

    expect(described_class.new('https://other.example.gov')).to_not be_paused
  end
end
