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

  it 'has only the published people by default, and is off' do
    expect(IdentityConfig.store.test_accounts_enabled).to eq(false)
    expect(IdentityConfig.store.test_accounts_allowed_issuers).to eq([])
    expect(described_class.usable_keys).to eq(described_class.published.keys)
    expect(described_class.find('payment_plan')).to be_nil
  end

  it 'finds a configured identity' do
    expect(find_with.pii).to have_attributes(first_name: 'Testy', phone_verified: true)
    expect(described_class.usable_keys).to include('payment_plan', 'itin_payment_plan', 'changed')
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

  describe 'the published people' do
    let(:people) { YAML.safe_load_file(Rails.root.join('config/test_personas.yml')) }
    let(:guide) { Rails.root.join('docs/test-personas.md').read }

    def label(number)
      "#{number.start_with?('9') ? 'ITIN' : 'SSN'} #{number}"
    end

    it 'can all be used' do
      expect(people.keys.map { |key| described_class.find(key) }).to all(be_present)
    end

    it 'includes people with an ITIN that the ITIN page accepts' do
      itins = people.keys.map { |key| described_class.find(key) }.select(&:itin?)

      expect(itins.length).to be >= 2
      itins.each do |identity|
        form = Idv::ItinFormatForm.new(nil)
        expect(form.submit(itin: identity.pii.ssn)).to be_success
      end
    end

    it 'gives everyone, and everyone in their household, a number of their own' do
      numbers = people.values.flat_map do |person|
        [person, *person['household']].map { |entry| entry['number'] }
      end

      expect(numbers).to all(match(described_class::NEVER_ISSUED_NUMBER))
      expect(numbers.uniq).to eq(numbers)
    end

    it 'matches the guide' do
      people.each do |key, person|
        name = "#{person['first_name']} #{person['last_name']}"
        row = [
          "#{name} (`#{key}`)", label(person['number']),
          *person.values_at('dob', 'about', 'outcome')
        ]
        expect(guide).to include("| #{row.join(' | ')} |")

        person['household'].to_a.each do |entry|
          row = [
            person['first_name'], "#{entry['name']}, #{entry['relationship'].downcase}",
            label(entry['number']), entry['dob']
          ]
          expect(guide).to include("| #{row.join(' | ')} |")
        end
      end
    end

    it 'can’t be changed by configuration' do
      enable_test_accounts(
        identities: { 'jordan' => TestAccountHelper::PAYMENT_PLAN_IDENTITY },
      )

      expect(described_class.find('jordan').pii).to have_attributes(
        first_name: 'Jordan', ssn: '555-00-1111',
      )
    end
  end
end
