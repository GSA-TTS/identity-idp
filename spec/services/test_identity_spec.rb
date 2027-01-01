require 'rails_helper'

RSpec.describe TestIdentity do
  include TestAccountHelper

  def find_with(**attributes)
    enable_test_accounts(
      identities: {
        'changed' => TestAccountHelper::PAYMENT_PLAN_IDENTITY.merge(attributes.stringify_keys),
      },
    )
    described_class.find('changed')
  end

  it 'has none by default' do
    expect(IdentityConfig.store.test_accounts_enabled).to eq(false)
    expect(IdentityConfig.store.test_accounts_allowed_issuers).to eq([])
    expect(described_class.usable_keys).to eq([])
    expect(described_class.find('payment_plan')).to be_nil
  end

  it 'finds a configured identity' do
    expect(find_with.pii).to have_attributes(first_name: 'Testy', phone_verified: true)
    expect(described_class.usable_keys).to eq(%w[payment_plan itin_payment_plan changed])
  end

  it 'takes only numbers that are never issued' do
    %w[123-00-4567 123004567 900-00-4567].each do |ssn|
      expect(find_with(ssn:)).to be_present, ssn
    end

    # A possible SSN, a possible ITIN, the sandbox's 900 and 666 numbers, and malformed numbers
    [
      '123-45-6789', '900-70-1234', '900-12-3456', '666-12-3456', '999999999',
      '123-00-45678', '', nil
    ].each do |ssn|
      expect(find_with(ssn:)).to be_nil, ssn.inspect
    end
  end

  it 'takes only phone numbers set aside for fiction, or none' do
    ['801-555-0100', '+1 (801) 555-0199', '8015550150', '', nil].each do |phone|
      expect(find_with(phone:)).to be_present, phone.inspect
    end

    ['801-555-0200', '801-444-0100', '801-555-01000'].each do |phone|
      expect(find_with(phone:)).to be_nil, phone
    end
  end

  it 'needs the rest of the person' do
    described_class::REQUIRED_ATTRIBUTES.each do |attribute|
      expect(find_with(attribute => '')).to be_nil, attribute.to_s
    end
  end

  it 'knows an ITIN from an SSN' do
    expect(find_with(ssn: '900-00-4567').number_type).to eq('itin')
    expect(find_with(ssn: '123-00-4567').number_type).to eq('ssn')
  end
end
