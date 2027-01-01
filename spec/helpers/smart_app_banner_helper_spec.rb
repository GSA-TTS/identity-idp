require 'rails_helper'

RSpec.describe SmartAppBannerHelper do
  describe '#smart_app_banner_tag' do
    let(:app_store_id) { '1234567890' }
    let(:sp_name) { nil }

    subject(:banner) { helper.smart_app_banner_tag }

    before do
      allow(IdentityConfig.store).to receive(:native_app_ios_app_store_id).and_return(app_store_id)
      sp_session = instance_double(NullServiceProviderSession, sp_name:)
      without_partial_double_verification do
        allow(helper).to receive(:decorated_sp_session).and_return(sp_session)
      end
    end

    it 'names the app for Safari' do
      expect(banner).to eq('<meta name="apple-itunes-app" content="app-id=1234567890">')
    end

    context 'when there is no App Store ID' do
      let(:app_store_id) { '' }

      it { is_expected.to be_nil }
    end

    context 'when the person is signing in to an agency' do
      let(:sp_name) { 'Agency of Testing' }

      it { is_expected.to be_nil }
    end
  end
end
