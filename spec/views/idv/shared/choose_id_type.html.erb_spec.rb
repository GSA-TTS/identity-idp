# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'idv/shared/choose_id_type.html.erb' do
  include Devise::Test::ControllerHelpers
  let(:presenter) { Idv::ChooseIdTypePresenter.new }
  let(:form_submit_url) { '/idv/choose_id_type' }
  let(:disable_passports) { false }
  let(:passport_cards_enabled) { false }
  let(:mdl_enabled) { true }
  let(:disable_mdl) { false }
  let(:auto_check_value) { :mobile_drivers_license }
  let(:show_verify_in_person) { false }
  let(:nds_layout) { false }

  let(:locals) do
    {
      presenter:,
      form_submit_url:,
      disable_passports:,
      passport_cards_enabled:,
      mdl_enabled:,
      disable_mdl:,
      auto_check_value:,
      show_verify_in_person:,
    }
  end

  before do
    allow(view).to receive(:nds_layout?).and_return(nds_layout)
  end

  subject(:rendered) do
    render template: 'idv/shared/choose_id_type', locals: locals
  end

  context 'standard layout' do
    it 'renders the form with available id options' do
      expect(rendered).to have_css('input[type=radio][value=state_id_card]')
      expect(rendered).to have_css('input[type=radio][value=passport]')
      expect(rendered).to have_css(
        'input[type=radio][value=mobile_drivers_license]:not([disabled])',
      )
    end

    context 'when mdl is disabled (e.g. after undetected mDL redirect)' do
      let(:mdl_enabled) { false }
      let(:disable_mdl) { true }
      let(:auto_check_value) { :state_id_card }

      it 'renders the mdl option disabled' do
        expect(rendered).to have_css(
          'input[type=radio][value=mobile_drivers_license][disabled]',
        )
      end

      it 'pre-checks the state_id_card option' do
        expect(rendered).to have_css(
          'input[type=radio][value=state_id_card][checked]',
        )
      end
    end
  end

  context 'NDS layout' do
    let(:nds_layout) { true }

    it 'renders the NDS form with available id options' do
      expect(rendered).to have_css('input[type=radio][value=state_id_card]')
      expect(rendered).to have_css('input[type=radio][value=passport]')
      expect(rendered).to have_css(
        'input[type=radio][value=mobile_drivers_license]:not([disabled])',
      )
    end

    it 'marks the required id type radios valid until they are validated' do
      expect(rendered).to have_css(
        'input[type=radio][required][aria-invalid="false"]',
        visible: :all,
      )
      expect(rendered).not_to have_css(
        'input[type=radio][required]:not([aria-invalid="false"])',
        visible: :all,
      )
    end

    context 'when mdl is disabled (e.g. after undetected mDL redirect)' do
      let(:mdl_enabled) { false }
      let(:disable_mdl) { true }
      let(:auto_check_value) { :state_id_card }

      it 'renders the mdl option disabled' do
        expect(rendered).to have_css(
          'input[type=radio][value=mobile_drivers_license][disabled]',
        )
      end

      it 'pre-checks the state_id_card option' do
        expect(rendered).to have_css(
          'input[type=radio][value=state_id_card][checked]',
        )
      end
    end

    context 'when passports are unavailable' do
      let(:disable_passports) { true }

      it 'explains why the passport option is disabled' do
        expect(rendered).to have_content(t('doc_auth.info.dos_passport_api_down_message'))
      end
    end

    context 'in the hybrid flow' do
      let(:presenter) { Idv::HybridMobile::ChooseIdTypePresenter.new }
      let(:collecting_enabled) { true }
      let(:locals) do
        super().merge(
          threatmetrix_session_id: 'session-id',
          threatmetrix_javascript_urls: ['/threatmetrix.js'],
          threatmetrix_iframe_url: '/threatmetrix',
        )
      end

      before do
        allow(view).to receive(:decorated_sp_session)
          .and_return(instance_double(ServiceProviderSession, sp_name: 'Test SP'))
        allow(FeatureManagement).to receive(:proofing_device_hybrid_profiling_collecting_enabled?)
          .and_return(collecting_enabled)
      end

      it 'renders the device profiling script' do
        expect(rendered).to have_css('script[src="/threatmetrix.js"]', visible: :all)
      end

      context 'when hybrid device profiling is off' do
        let(:collecting_enabled) { false }

        it 'does not render the device profiling script' do
          expect(rendered).not_to have_css('script[src="/threatmetrix.js"]', visible: :all)
        end
      end

      context 'when passports are unavailable' do
        let(:disable_passports) { true }

        it 'explains why the passport option is disabled' do
          expect(rendered).to have_content(t('doc_auth.info.dos_passport_api_down_message'))
        end
      end
    end
  end
end
