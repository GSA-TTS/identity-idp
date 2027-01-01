require 'rails_helper'

RSpec.describe Reports::MonthHelper do
  include Reports::MonthHelper

  describe '.months' do
    it 'breaks a range into months' do
      expect(months(Date.new(2021, 3, 15)..Date.new(2021, 5, 15))).to eq(
        [
          Date.new(2021, 3, 15)..Date.new(2021, 3, 31),
          Date.new(2021, 4, 1)..Date.new(2021, 4, 30),
          Date.new(2021, 5, 1)..Date.new(2021, 5, 15),
        ],
      )
    end

    it 'does not double-count when first and last are the same month' do
      expect(months(Date.new(2022, 1, 1)..Date.new(2022, 1, 31))).to eq(
        [
          Date.new(2022, 1, 1)..Date.new(2022, 1, 31),
        ],
      )
    end

    it 'correctly returns a partial month when the first month is a partial month' do
      expect(months(Date.new(2022, 1, 1)..Date.new(2022, 1, 28))).to eq(
        [
          Date.new(2022, 1, 1)..Date.new(2022, 1, 28),
        ],
      )
    end

    it 'includes the last day when the range ends on the first of a month' do
      expect(months(Date.new(2021, 3, 15)..Date.new(2021, 5, 1))).to eq(
        [
          Date.new(2021, 3, 15)..Date.new(2021, 3, 31),
          Date.new(2021, 4, 1)..Date.new(2021, 4, 30),
          Date.new(2021, 5, 1)..Date.new(2021, 5, 1),
        ],
      )
    end
  end
end
