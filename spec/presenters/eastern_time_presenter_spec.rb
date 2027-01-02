require 'rails_helper'

RSpec.describe EasternTimePresenter do
  describe '#to_s' do
    it 'returns the formatted timestamp in a string' do
      str = '2017-04-12 18:19:18 UTC'
      timestamp = Time.zone.parse(str)

      expect(EasternTimePresenter.new(timestamp).to_s).to eq(
        'April 12, 2017 at 2:19 PM (Eastern)',
      )
    end

    it 'formats the timestamp without English words in Chinese' do
      timestamp = Time.zone.parse('2017-04-12 18:19:18 UTC')

      I18n.with_locale(:zh) do
        expect(EasternTimePresenter.new(timestamp).to_s).to eq('4月 12, 2017，2:19 下午（东部）')
      end
    end
  end
end
