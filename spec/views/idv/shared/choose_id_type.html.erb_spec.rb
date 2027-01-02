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
  end

  context 'on the phone in the hybrid flow' do
    let(:presenter) { Idv::HybridMobile::ChooseIdTypePresenter.new }
    let(:sp_name) { nil }

    before do
      allow(FeatureManagement).to receive(:proofing_device_hybrid_profiling_collecting_enabled?)
        .and_return(false)
      allow(view).to receive(:decorated_sp_session)
        .and_return(instance_double(ServiceProviderSession, sp_name:))
    end

    [false, true].each do |nds|
      context "with nds_layout #{nds}" do
        let(:nds_layout) { nds }

        context 'without a partner' do
          it 'says what Login.gov is used for without naming a partner' do
            expect(rendered).to have_content(
              strip_tags(
                t('doc_auth.hybrid_flow_warning.explanation_non_sp_html', app_name: APP_NAME),
              ),
            )
            expect(rendered).not_to have_content(' to access .')
          end

          it 'keeps the warning for someone who did not ask for the link' do
            expect(rendered).to have_content(
              'Only add your ID if you asked Login.gov to verify your ID using your phone.',
            )
          end
        end

        context 'with a partner' do
          let(:sp_name) { 'Test Partner' }

          it 'names the partner' do
            expect(rendered).to have_content(
              strip_tags(
                t(
                  'doc_auth.hybrid_flow_warning.explanation_html',
                  app_name: APP_NAME,
                  service_provider_name: sp_name,
                ),
              ),
            )
          end
        end
      end
    end
  end
end
