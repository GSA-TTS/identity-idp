require 'rails_helper'

RSpec.describe AgencyMessageDeviceForm do
  let(:user) { create(:user) }
  let(:agency) { register_message_sender(user:).issuer }
  let(:key) { public_jwk_for(new_sealing_key) }

  def submit(key:, agency: self.agency, user: self.user)
    described_class.new(user:, agency:, key:).submit
  end

  it 'keeps one record for a key that is registered again' do
    expect(submit(key:)).to be_success
    expect(submit(key:)).to be_success

    expect(user.agency_message_devices.count).to eq(1)
  end

  it 'refuses a key that another agency already has, which would link the two' do
    submit(key:)
    result = submit(key:, agency: register_message_sender(user:).issuer)

    expect(result.first_error_message).to eq('key_in_use')
    expect(user.agency_message_devices.sole.issuer).to eq(agency)
  end

  it 'refuses a key that another person already has' do
    submit(key:)
    other = create(:user)
    service_provider_record = ServiceProvider.find_by(issuer: agency)
    create(:service_provider_identity, user: other, service_provider_record:)

    expect(submit(key:, user: other).first_error_message).to eq('key_in_use')
  end

  it 'refuses an agency the person has never signed in to, and does not log what was sent' do
    result = submit(key:, agency: register_message_sender.issuer)

    expect(result.first_error_message).to eq('unknown_agency')
    expect(result.to_h[:issuer]).to be_nil
    expect(user.agency_message_devices).to be_empty
  end

  it 'refuses a point that is not on the curve' do
    result = submit(key: { **key, y: key[:x] })

    expect(result.first_error_message).to eq('invalid_key')
    expect(user.agency_message_devices).to be_empty
  end

  context 'at the limit for one agency' do
    let!(:devices) do
      create_list(
        :agency_message_device, AgencyMessageDevice::MAX_PER_AGENCY, user:, issuer: agency
      )
    end
    let!(:other_device) { create(:agency_message_device, user:) }

    it 'drops the phone that registered longest ago' do
      submit(key:)

      expect(user.agency_message_devices.where(issuer: agency).count)
        .to eq(AgencyMessageDevice::MAX_PER_AGENCY)
      expect(AgencyMessageDevice.exists?(devices.first.id)).to eq(false)
      expect(AgencyMessageDevice.exists?(other_device.id)).to eq(true)
    end

    it 'drops nothing when a phone it knows registers again' do
      submit(key: devices.first.public_key)

      expect(user.agency_message_devices).to match_array([*devices, other_device])
    end
  end
end
