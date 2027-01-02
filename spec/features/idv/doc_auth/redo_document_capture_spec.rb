require 'rails_helper'

RSpec.feature 'retrying passport photos', :js do
  include IdvStepHelper
  include DocAuthHelper
  include DocCaptureHelper
  include AbTestsHelper

  let(:fake_analytics) { FakeAnalytics.new }
  let(:attempts_api_tracker) { AttemptsApiTrackingHelper::FakeAttemptsTracker.new }

  before(:each) do
    allow_any_instance_of(ApplicationController).to receive(:analytics).and_return(fake_analytics)
    allow_any_instance_of(ApplicationController).to receive(:attempts_api_tracker).and_return(
      attempts_api_tracker,
    )
    allow_any_instance_of(ServiceProviderSession).to receive(:sp_name).and_return(@sp_name)
    allow(IdentityConfig.store).to receive(:doc_auth_mock_dos_api).and_return(true)
  end

  before(:all) do
    @sp_name = 'Test SP'
    @user = user_with_2fa
  end

  after(:all) { @user.destroy }

  context 'standard desktop passport flow', allow_browser_log: true do
    before do
      allow(IdentityConfig.store).to receive(:doc_auth_passports_enabled).and_return(true)
      allow(IdentityConfig.store).to receive(:doc_auth_passports_percent).and_return(100)
      stub_request(:get, IdentityConfig.store.dos_passport_composite_healthcheck_endpoint)
        .to_return({ status: 200, body: { status: 'UP' }.to_json })
      reload_ab_tests
      sign_in_and_2fa_user(@user)
      complete_doc_auth_steps_before_hybrid_handoff_step
    end

    after do
      reload_ab_tests
    end

    it 'shows only one image on review step if passport selected' do
      expect(page).to have_content(t('doc_auth.headings.upload_from_computer'))
      click_on t('forms.buttons.upload_photos')
      expect(page).to have_current_path(idv_choose_id_type_url)
      choose(t('doc_auth.forms.id_type_preference.passport'))
      click_on t('forms.buttons.continue')
      expect(page).to have_current_path(idv_document_capture_url)
      # Attach fail images and then continue to retry
      attach_passport_image(
        Rails.root.join(
          'spec', 'fixtures',
          'passport_bad_mrz_credential.yml'
        ),
      )
      submit_images
      expect(page).to have_current_path(idv_document_capture_url)
      click_on t('idv.failure.button.warning')
      expect(page).to have_content(t('doc_auth.headings.document_capture_passport'))
      expect(page).not_to have_content(t('doc_auth.headings.document_capture_back'))
      expect(page).to have_content(t('doc_auth.headings.review_issues_passport'))
      expect(page).to have_content(t('doc_auth.info.review_passport'))
    end
  end

  context 'standard mobile passport flow', allow_browser_log: true do
    before do
      allow(IdentityConfig.store).to receive(:doc_auth_passports_enabled).and_return(true)
      allow(IdentityConfig.store).to receive(:doc_auth_passports_percent).and_return(100)
      stub_request(:get, IdentityConfig.store.dos_passport_composite_healthcheck_endpoint)
        .to_return({ status: 200, body: { status: 'UP' }.to_json })
      reload_ab_tests
    end

    after do
      reload_ab_tests
    end

    it 'shows only one image on review step if passport selected' do
      perform_in_browser(:mobile) do
        sign_in_and_2fa_user(@user)
        complete_doc_auth_steps_before_document_capture_step(
          choose_id_type: Idp::Constants::DocumentTypes::PASSPORT,
        )
        expect(page).to have_current_path(idv_document_capture_url)
        # Attach fail images and then continue to retry
        attach_passport_image(
          Rails.root.join(
            'spec', 'fixtures',
            'passport_bad_mrz_credential.yml'
          ),
        )
        submit_images
        expect(page).to have_current_path(idv_document_capture_url)
        click_on t('idv.failure.button.warning')
        expect(page).to have_content(t('doc_auth.headings.document_capture_passport'))
        expect(page).not_to have_content(t('doc_auth.headings.document_capture_back'))
        expect(page).to have_content(t('doc_auth.headings.review_issues_passport'))
        expect(page).to have_content(t('doc_auth.info.review_passport'))
      end
    end
  end
end
