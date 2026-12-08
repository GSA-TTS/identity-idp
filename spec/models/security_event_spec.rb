require 'rails_helper'

RSpec.describe SecurityEvent do
  describe '#name_update_mismatch' do
    let(:pii) { Pii::Attributes.new(first_name: 'Jane', last_name: 'Smith', dob: '04/01/1990') }
    let(:payload) do
      { first_name: 'jane',
        last_name: 'Doe',
        prior_first_name: 'JANE',
        prior_last_name: 'smith',
        dob: '1990-04-01' }
    end

    def mismatch(**changes)
      described_class.new(name_payload: payload.merge(changes)).name_update_mismatch(pii)
    end

    it 'compares names case-insensitively and accepts legacy date formats' do
      expect(mismatch).to be_nil
    end

    it 'names the reason a change does not belong to the profile' do
      expect(mismatch(prior_last_name: 'Jones')).to eq(:prior_name)
      expect(mismatch(first_name: 'Janet')).to eq(:first_name_changed)
      expect(mismatch(dob: '1991-04-01')).to eq(:dob)
    end
  end
end
